class Macros::ExecutionService < ActionService
  def initialize(macro, conversation, user)
    super(conversation)
    @macro = macro
    @account = macro.account
    @user = user
    # Who could answer when the macro started keeps answering in its later
    # steps, as in "pass it on and say goodbye".
    rule = Conversations::ReplyRule.new(conversation: conversation, user: user)
    @could_reply = rule.can_reply?
    @held_status = rule.holds_status?
    Current.user = user
  end

  def perform
    @macro.actions.each { |action| execute_action(action) }
  ensure
    Current.reset
  end

  def execute_action(action)
    action = action.with_indifferent_access
    return if stopped_by_blacklist?(action[:action_name], :macro)

    send(action[:action_name], action[:action_params])
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: @account).capture_exception
  end

  private

  def assign_agent(agent_ids)
    agent_ids = agent_ids.map { |id| id == 'self' ? @user.id : id }
    rule = reply_rule
    target = agent_ids[0] == 'nil' ? nil : agent_ids[0]
    return skip_for_reply_rule unless rule.can_change_assignee?(target)

    super(agent_ids)
  end

  # A team without the responsible person takes the conversation: it waits in the queue, like a transfer.
  def assign_team(team_ids = [])
    rule = reply_rule
    return skip_for_reply_rule unless rule.manages?

    @conversation.joins_team_queue = rule.team_takes_away?(@account.teams.find_by(id: team_ids[0]))
    super
  ensure
    @conversation.joins_team_queue = nil
  end

  def remove_assigned_team(params)
    return skip_for_reply_rule unless reply_rule.manages?

    super
  end

  # What each step leaves the conversation as; blocking the contact is none of the statuses.
  STEP_STATUSES = { snooze_conversation: 'snoozed', resolve_conversation: 'resolved', open_conversation: 'open',
                    pending_conversation: 'pending', mute_conversation: 'muted', change_status: nil }.freeze

  STEP_STATUSES.each do |step, status|
    define_method(step) do |params|
      return skip_for_reply_rule unless @held_status || reply_rule.can_change_status?(status || params[0])

      super(params)
    end
  end

  def remove_assigned_agent(params)
    return skip_for_reply_rule unless reply_rule.can_change_assignee?(nil)

    super
  end

  def refused_by_pending_rule?(status)
    super.tap { |refused| note_skipped('pending_refused') if refused }
  end

  def add_private_note(message)
    return if conversation_a_tweet?

    params = { content: message[0], private: true }

    # Added reload here to ensure conversation us persistent with the latest updates
    mb = Messages::MessageBuilder.new(@user, @conversation.reload, params)
    mb.perform
  end

  def send_message(message)
    return if conversation_a_tweet?
    return skip_for_reply_rule unless @could_reply || reply_rule.can_reply?

    params = { content: message[0], private: false }.merge(run_mark)

    # Added reload here to ensure conversation us persistent with the latest updates
    mb = Messages::MessageBuilder.new(@user, @conversation.reload, params)
    mb.perform
  end

  def send_attachment(blob_ids)
    return if conversation_a_tweet?

    blobs = @macro.files.blobs.where(id: blob_ids)

    return if blobs.blank?
    return skip_for_reply_rule unless @could_reply || reply_rule.can_reply?

    params = { content: nil, private: false, attachments: blobs }.merge(run_mark)

    # Added reload here to ensure conversation us persistent with the latest updates
    mb = Messages::MessageBuilder.new(@user, @conversation.reload, params)
    mb.perform
  end

  # "Só o atribuído responde": a macro does for the person who runs it only what
  # they could do by hand. In a conversation they cannot answer (or pass on),
  # the step is skipped and the conversation says so, once per macro.
  def reply_rule
    Conversations::ReplyRule.new(conversation: @conversation.reload, user: @user)
  end

  def skip_for_reply_rule
    return if @reply_rule_noted

    @reply_rule_noted = true
    note_skipped('reply_refused')
  end

  def note_skipped(reason)
    @conversation.messages.create!(account_id: @conversation.account_id, inbox_id: @conversation.inbox_id,
                                   message_type: :activity, content: skipped_note(reason))
  end

  def skipped_note(reason)
    locale = @account.locale.presence
    locale = I18n.default_locale unless locale && I18n.available_locales.map(&:to_s).include?(locale.to_s)
    name = @macro.respond_to?(:macro_name) ? @macro.macro_name : @macro.name
    I18n.with_locale(locale) { I18n.t("conversations.activity.macro.#{reason}", macro: name, user_name: @user.name) }
  end

  # A macro that waits for the customer's silence says so in its messages: the
  # AI keeps the conversation (CrmAiAgentListener#human_takeover).
  def run_mark
    @macro.is_a?(MacroRun) ? { content_attributes: { macro_run_id: @macro.id } } : {}
  end

  def send_webhook_event(webhook_url)
    payload = @conversation.webhook_data.merge(event: 'macro.executed')
    WebhookJob.perform_later(webhook_url.first, payload)
  end
end
