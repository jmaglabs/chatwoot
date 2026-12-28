# What the daily audit (Crm::Ai::DailyAudit) rates on one day of an account:
#   - conversations with a public reply on that day, in the chosen inboxes.
#     Handled by 'human' when a person replied that day (the last one who did is
#     the agent), else by 'ai' when one of the account's AI agents replied;
#     replies only from other bots are not rated;
#   - calls of that day (WhatsApp and Twilio), handled by people. A WhatsApp
#     call with a transcript is read like a conversation; any other call only
#     gives its data: direction, status, duration, missed and called back.
# Skips what already has a review that day, so a second run never repeats work,
# except a review with an error or one an administrator marked to be rated again.
#
# only: conversation ids an administrator picked (Auditoria da IA > Conversas):
# just those conversations, whatever the inboxes and the audience chosen for
# the daily audit, and no calls. With follow_setting (a reading of the Curador
# e Auditor that also rates, see Crm::Ai::AuditPart), only those conversations
# but still in the chosen inboxes and audience.
#
# after({ 'Conversation' => 120, ... }): the last id of each type a daily run in
# batches already tried: the next batch goes on from there, so what could not be
# rated (no key, a failed new rating) is tried once in a run.
class Crm::Ai::AuditSubjects
  Subject = Struct.new(:record, :channel, :handled_by, :agent_id, :crm_ai_agent, :conversation, :lines, :call_data,
                       keyword_init: true) do
    # Whether there is a service to rate: a call, or a conversation where the customer ever wrote
    # (a photo or an audio counts), even if not on the day.
    def customer?
      return true unless channel == 'conversation'

      lines.any? { |line| line.start_with?(CUSTOMER_LINE) } || Crm::Ai::CustomerSpeech.in?(conversation)
    end
  end
  CUSTOMER_LINE = 'Customer: '.freeze
  CALL_MODELS = [WhatsappVoiceCall, TwilioVoiceCall].freeze
  CALL_SPEAKERS = { 'agent' => 'Human agent', 'contact' => 'Customer' }.freeze
  MISSED_STATUSES = %w[missed rejected].freeze
  HISTORY_LIMIT = 40
  MESSAGE_CHARS = 600

  def initialize(account, setting, date, only: nil, follow_setting: false)
    @account = account
    @setting = setting
    @date = date
    @only = only
    @follow_setting = follow_setting
    @after = {}
  end

  # Goes on after the last id of each type; returns self.
  def after(ids)
    @after = ids
    self
  end

  def range
    @range ||= ActiveSupport::TimeZone[Crm::Ai::Budget.timezone_for(@account)].local(@date.year, @date.month, @date.day).all_day
  end

  # Lazy and without a ceiling: the audit stops at its batch or its daily limit,
  # and the next batch goes on from the last one tried (after).
  def conversations
    scope = @account.conversations.where(id: day_replies.select(:conversation_id))
                    .where.not(id: reviewed_ids(Conversation.name)).where(id: next_ids(Conversation))
    scope = scope.where(id: @only) if @only
    scope = scope.where(inbox_id: @setting.inbox_ids) if !picked? && @setting.inbox_ids.present?
    scope.find_each.lazy.filter_map { |conversation| conversation_subject(conversation) }
  end

  def calls
    return [] unless @only.nil? && @setting.include_calls? && @setting.rates_humans?

    CALL_MODELS.lazy.flat_map { |model| day_calls(model).find_each.lazy }.map { |call| call_subject(call) }
  end

  private

  # Conversations an administrator picked, whatever the inboxes and the audience.
  def picked?
    !@only.nil? && !@follow_setting
  end

  def day_replies
    Message.where(account_id: @account.id, message_type: :outgoing, private: false, created_at: range,
                  sender_type: %w[User AgentBot])
  end

  def reviewed_ids(type)
    CrmAiAuditReview.where(account_id: @account.id, report_date: @date, subject_type: type).settled.select(:subject_id)
  end

  def next_ids(model)
    (@after[model.name].to_i + 1)..
  end

  def conversation_subject(conversation)
    messages = day_messages(conversation)
    replies = messages.select(&:outgoing?).reverse
    human = replies.find { |message| message.sender_type == 'User' }
    return human_subject(conversation, messages, human) if human

    ai_subject(conversation, messages, replies)
  end

  def human_subject(conversation, messages, human)
    return unless picked? || @setting.rates_humans?

    Subject.new(record: conversation, channel: 'conversation', handled_by: 'human', agent_id: human.sender_id,
                conversation: conversation, lines: lines(messages))
  end

  def ai_subject(conversation, messages, replies)
    return unless picked? || @setting.rates_ai?

    bot = replies.find { |message| message.sender_type == 'AgentBot' }
    agent = bot && CrmAiAgent.find_by(account_id: @account.id, agent_bot_id: bot.sender_id)
    return if agent.nil?

    Subject.new(record: conversation, channel: 'conversation', handled_by: 'ai', crm_ai_agent: agent,
                conversation: conversation, lines: lines(messages))
  end

  def day_messages(conversation)
    conversation.messages.where(created_at: range, private: false, message_type: %i[incoming outgoing])
                .where.not(content: [nil, ''])
                .reorder(id: :desc).limit(HISTORY_LIMIT).to_a.reverse
  end

  def lines(messages)
    messages.map { |message| "#{speaker(message)}: #{message.content.to_s.squish.truncate(MESSAGE_CHARS)}" }
  end

  def speaker(message)
    return 'Customer' if message.incoming?

    message.sender_type == 'User' ? 'Human agent' : 'AI agent'
  end

  def day_calls(model)
    scope = model.where(account_id: @account.id, created_at: range).where.not(status: model::LIVE_STATUSES)
                 .where.not(id: reviewed_ids(model.name)).where(id: next_ids(model))
    scope = scope.where(inbox_id: @setting.inbox_ids) if @setting.inbox_ids.present?
    scope
  end

  def call_subject(call)
    Subject.new(record: call, channel: 'call', handled_by: 'human', agent_id: call.agent_id, conversation: call.conversation,
                lines: call_lines(call), call_data: call_data(call))
  end

  # Only WhatsApp keeps a transcript (made by Meta when the inbox asks for it).
  def call_lines(call)
    return [] unless call.is_a?(WhatsappVoiceCall) && call.capture_ready?('transcript')

    text = Whatsapp::VoiceCalls::Transcript.new(call).to_text(CALL_SPEAKERS)
    text.split("\n").last(HISTORY_LIMIT).map { |line| line.squish.truncate(MESSAGE_CHARS) }
  rescue StandardError
    []
  end

  def call_data(call)
    missed = call.direction == 'inbound' && MISSED_STATUSES.include?(call.status)
    { 'direction' => call.direction, 'status' => call.status, 'duration_seconds' => call.duration_seconds.to_i,
      'missed' => missed, 'callback' => missed && called_back?(call) }
  end

  # A later outbound call to the same contact, on any phone channel.
  def called_back?(call)
    return false if call.contact_id.nil?

    CALL_MODELS.any? do |model|
      model.where(account_id: @account.id, contact_id: call.contact_id, direction: 'outbound')
           .where(model.arel_table[:created_at].gt(call.created_at)).exists?
    end
  end
end
