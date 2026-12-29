# What the daily audit (Crm::Ai::DailyAudit) rates on one day of an account:
#   - conversations with a public reply on that day, in the chosen inboxes.
#     Handled by 'human' when a person replied that day (the last one who did is
#     the agent), else by 'ai' when one of the account's AI agents replied;
#     replies only from other bots are not rated;
#   - calls of that day (WhatsApp and Twilio), handled by people or, on a phone
#     call the AI took to the end, by the AI agent. A call with a transcript or a
#     recording (Crm::Ai::CallText) is read like a conversation; any other call only
#     gives its data: direction, status, duration, missed and called back.
# Skips what already has a review that day, so a second run never repeats work,
# except a review with an error, one an administrator marked to be rated again and
# a call saved without a text that has one, or a recording, now.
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
                       :call_text, keyword_init: true) do
    # Whether there is a service to rate: a call, or a conversation where the customer ever wrote
    # (a photo or an audio counts), even if not on the day.
    def customer?
      return true unless channel == 'conversation'

      lines.any? { |line| line.start_with?(CUSTOMER_LINE) } || Crm::Ai::CustomerSpeech.in?(conversation)
    end

    # A call without a text yet, but with a recording to make it from.
    def recorded?
      lines.blank? && call_text&.recorded? == true
    end
  end
  CUSTOMER_LINE = 'Customer: '.freeze
  CALL_MODELS = [WhatsappVoiceCall, TwilioVoiceCall].freeze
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
    return [] unless @only.nil? && @setting.include_calls?

    CALL_MODELS.lazy.flat_map { |model| day_calls(model).find_each.lazy }.filter_map { |call| call_subject(call) }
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

  # A call saved without a text may have one now (#still_without_text?).
  def rated_calls(type)
    CrmAiAuditReview.where(account_id: @account.id, report_date: @date, subject_type: type).settled
                    .where.not(status: CrmAiAuditReview::NO_TRANSCRIPT).select(:subject_id)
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
                 .where.not(id: rated_calls(model.name)).where(id: next_ids(model))
    scope = scope.where(inbox_id: @setting.inbox_ids) if @setting.inbox_ids.present?
    scope
  end

  def call_subject(call)
    handler = call_handler(call)
    return if handler.nil?

    text = Crm::Ai::CallText.new(call)
    return if still_without_text?(call, text)

    Subject.new(record: call, channel: 'call', conversation: call.conversation, lines: text.lines, call_data: call_data(call),
                call_text: text, **handler)
  end

  # Saved without a text before, and there is still nothing to read.
  def still_without_text?(call, text)
    reasons = calls_without_text(call.class.name)
    return false unless reasons.key?(call.id)

    text.lines.empty? && (!text.recorded? || Crm::Ai::CallText::FINAL.include?(reasons[call.id]))
  end

  # { call id => why it had no text }
  def calls_without_text(type)
    @calls_without_text ||= Hash.new do |found, name|
      found[name] = CrmAiAuditReview.where(account_id: @account.id, report_date: @date, subject_type: name).settled
                                    .where(status: CrmAiAuditReview::NO_TRANSCRIPT).pluck(:subject_id, Arel.sql("call_data->>'reason'")).to_h
    end
    @calls_without_text[type]
  end

  # Who took the call, when this audit rates them.
  def call_handler(call)
    return ({ handled_by: 'human', agent_id: call.agent_id } if @setting.rates_humans?) unless call.try(:answered_by_ai?)

    agent = @setting.rates_ai? && CrmAiAgent.find_by(account_id: @account.id, id: call.details.dig('ai', 'agent_id'))
    { handled_by: 'ai', crm_ai_agent: agent } if agent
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
