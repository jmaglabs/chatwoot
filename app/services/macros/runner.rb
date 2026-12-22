# Runs a macro that has a "wait for silence" step (MacroRun).
#
# - The steps before the wait run at once. The steps after it only run when the
#   customer sent nothing for the whole time.
# - A customer message ends the run. A public message of ours (person, AI,
#   template) starts the count again.
# - Resolving the conversation by other means ends the run too.
# - Two workers never move the same run: it is claimed under its row lock.
# - `cursor` is saved step by step, so a pass cut by a restart goes on from
#   where it stopped. What reaches the customer or leaves the system is marked
#   before it runs: after a cut, losing one message is better than repeating it.
class Macros::Runner
  ONCE_ONLY = %w[send_message send_attachment add_private_note send_email_transcript send_webhook_event].freeze
  CUSTOMER_FACING = %w[send_message send_attachment].freeze
  OUR_MESSAGES = %i[outgoing template].freeze

  def self.start(macro:, conversation:, user:)
    run = MacroRun.start(macro: macro, conversation: conversation, user: user)
    new(run).execute if run
  end

  def initialize(run)
    @run = run
    @conversation = run.conversation
  end

  # The time is over (or a cut pass has to go on).
  def advance!
    execute if claim
  end

  # Something happened in the conversation: ends the wait or counts again. It
  # reads the conversation, not the event, so late or repeated events are harmless.
  def sync!
    @run.with_lock { recount if @run.waiting? && !interrupted? }
  end

  def cancel!(user)
    @run.with_lock { @run.active? && @run.finish!(:cancelled, 'cancelled_by_agent', cancelled_by: user) }
  end

  def execute
    @open_at_start = !@conversation.reload.resolved?
    service = Macros::ExecutionService.new(@run, @conversation, @run.user)
    while @run.step
      return cancel_answered if answered?
      return start_wait if Macros::SilenceStep.wait?(@run.step)
      return unless run_step(service)
    end
    @run.with_lock { @run.finish!(:completed, 'finished') if @run.running? }
    cancel_answered if answered?
  ensure
    Current.reset
  end

  private

  def claim
    @run.with_lock do
      next resume if @run.stale?
      next false if !@run.waiting? || interrupted?

      recount
      next false if @run.wake_at.future?
      next lose_access unless access?

      note('continued')
      @run.update!(status: :running, cursor: @run.cursor + 1)
    end
  end

  def resume
    access? ? @run.touch : lose_access # rubocop:disable Rails/SkipsModelValidations
  end

  def start_wait
    @run.with_lock do
      next unless @run.running?

      now = Time.current
      @run.update!(status: :waiting, waiting_since: now, wake_at: now + Macros::SilenceStep.duration(@run.step),
                   # A second wait still minds an answer that came since the first one.
                   since_message_id: @run.since_message_id || customer_messages.maximum(:id) || 0,
                   resolved_before_wait: @conversation.reload.resolved?)
    end
  end

  def recount
    last = @conversation.messages.where(message_type: OUR_MESSAGES, private: false).maximum(:created_at)
    return if last.nil? || last <= @run.waiting_since

    @run.update!(waiting_since: last, wake_at: last + Macros::SilenceStep.duration(@run.step))
  end

  def interrupted?
    return @run.finish!(:cancelled, 'customer_replied') if answered?

    @run.finish!(:cancelled, 'conversation_resolved') if @conversation.reload.resolved? && !@run.resolved_before_wait
  end

  def answered?
    @run.since_message_id.present? && customer_messages.exists?(['id > ?', @run.since_message_id])
  end

  def customer_messages
    @conversation.messages.incoming.where(private: false)
  end

  # The customer answered while the last steps ran: what is left does not run and,
  # if this macro resolved the conversation, it opens again like with any message.
  def cancel_answered
    @run.with_lock { @run.finish!(:cancelled, 'customer_replied') if @run.running? }
    Message.find(customer_messages.maximum(:id)).send(:reopen_conversation) if @open_at_start
  end

  def run_step(service)
    step = @run.step
    name = step['action_name'].to_s
    return move_on && note('window_closed') if CUSTOMER_FACING.include?(name) && !@conversation.reload.can_reply?
    return move_on && (service.execute_action(step) || true) if ONCE_ONLY.include?(name)

    service.execute_action(step)
    move_on
  end

  # False when someone cancelled the macro meanwhile.
  def move_on
    @run.with_lock { @run.running? && @run.update!(cursor: @run.cursor + 1) }
  end

  # The steps run in the name of who started the macro: they still need access.
  def access?
    account_user = @run.account.account_users.find_by(user_id: @run.user_id) if @run.user_id
    return false if account_user.nil?

    context = { user: @run.user, account: @run.account, account_user: account_user }
    ConversationPolicy.new(context, @conversation).show? && MacroPolicy.new(context, @run.macro).allows_actions?(@run.actions.drop(@run.cursor))
  end

  def lose_access
    note('access_lost')
    @run.finish!(:cancelled, 'access_lost')
    false
  end

  # A line in the conversation, as nobody may be looking when the macro goes on.
  def note(key)
    content = I18n.with_locale(@run.account.locale || I18n.default_locale) do
      duration = Macros::SilenceStep.label(@run.step) if Macros::SilenceStep.wait?(@run.step)
      I18n.t("conversations.activity.macro.#{key}", macro: @run.macro_name, duration: duration)
    end
    params = { account_id: @run.account_id, inbox_id: @conversation.inbox_id, message_type: :activity, content: content }
    ActiveRecord.after_all_transactions_commit { Conversations::ActivityMessageJob.perform_later(@conversation, params) }
    true
  end
end
