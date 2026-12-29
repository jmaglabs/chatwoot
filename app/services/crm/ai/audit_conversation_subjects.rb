# The conversations of Crm::Ai::AuditSubjects: the ones answered on the day, in one of the statuses the
# administrator chose (resolved and snoozed by default), and the ones answered on an earlier day that only
# now got to one of them (CrmAiAuditWait). What is read goes from the first day not rated yet to the end of the day.
module Crm::Ai::AuditConversationSubjects
  HISTORY_LIMIT = 40

  # Lazy and without a ceiling: the audit stops at its batch or its daily limit,
  # and the next batch goes on from the last one tried (after).
  def conversations
    scope = answered.where.not(id: reviewed_ids(Conversation.name)).where(id: next_ids(Conversation))
    scope = scope.where(id: @only) if @only
    scope = in_status(of_the_setting(scope)).where.not(id: covered_ids) unless picked?
    scope.find_each.lazy.filter_map { |conversation| conversation_subject(conversation) }
  end

  # The ones answered on the day and not in one of the statuses yet are rated when they get there. Not the ones
  # already rated on this day (even if marked to be rated again) or on a later one: their wait would read it twice.
  def wait_for_status!
    scope = of_the_setting(@account.conversations.where(id: day_replies.select(:conversation_id)))
    scope = scope.where.not(status: @setting.conversation_statuses)
    [reviewed_ids(Conversation.name), marked_ids, rated_later_ids].each { |ids| scope = scope.where.not(id: ids) }
    CrmAiAuditWait.start!(@account, scope.pluck(:id), @date)
  end

  # After its rating was saved.
  def finish_wait!(conversation)
    later = replies.where(conversation_id: conversation.id).exists?(created_at: range.end.next_day.beginning_of_day..)
    CrmAiAuditWait.finish!(conversation, @date, answered_later: later)
  end

  private

  # Conversations an administrator picked, whatever the inboxes, the audience and the statuses.
  def picked?
    !@only.nil? && !@follow_setting
  end

  def of_the_setting(scope)
    @setting.inbox_ids.present? ? scope.where(inbox_id: @setting.inbox_ids) : scope
  end

  # One marked to be rated again was already rated in one of them.
  def in_status(scope)
    scope.where(status: @setting.conversation_statuses).or(scope.where(id: marked_ids))
  end

  # On the day, before it and waiting since then, or marked to be rated again.
  def answered
    @account.conversations.where(id: day_replies.select(:conversation_id))
            .or(@account.conversations.where(id: waiting.select(:conversation_id)))
            .or(@account.conversations.where(id: marked_ids))
  end

  def replies
    Message.where(account_id: @account.id, message_type: :outgoing, private: false, sender_type: %w[User AgentBot])
  end

  def day_replies
    replies.where(created_at: range)
  end

  def waiting
    CrmAiAuditWait.where(account_id: @account.id, since: ..@date)
  end

  def marked_ids
    CrmAiAuditReview.where(account_id: @account.id, report_date: @date, subject_type: Conversation.name)
                    .where.not(reaudit_requested_at: nil).select(:subject_id)
  end

  # Rated on a later day together with this one.
  def covered_ids
    CrmAiAuditReview.covering(@date).where(account_id: @account.id, subject_type: Conversation.name).settled.select(:subject_id)
  end

  def rated_later_ids
    CrmAiAuditReview.where(account_id: @account.id, subject_type: Conversation.name, report_date: (@date + 1)..).settled.select(:subject_id)
  end

  def conversation_subject(conversation)
    since = first_day(conversation)
    messages = day_messages(conversation, since)
    replies = messages.select(&:outgoing?).reverse
    human = replies.find { |message| message.sender_type == 'User' }
    subject = human ? human_subject(conversation, messages, human) : ai_subject(conversation, messages, replies)
    # Answered only by who the audit does not rate: nothing to wait for.
    finish_wait!(conversation) if subject.nil?
    subject&.tap { |found| found.assign_period(since, @date, customer_wrote(conversation)) }
  end

  # The first day to read: of the rating to do again, or since when it waits.
  def first_day(conversation)
    marked = CrmAiAuditReview.where(account_id: @account.id, report_date: @date, subject: conversation).pick(:since)
    [marked || waiting.where(conversation_id: conversation.id).pick(:since), @date].compact.min
  end

  # When the customer wrote counts from the last rating on: a message of only the company after it is not a
  # service. For the ones an administrator picked, the customer ever wrote.
  def customer_wrote(conversation)
    return if picked?

    last = CrmAiAuditReview.where(account_id: @account.id, subject: conversation, report_date: ...@date).settled
                           .order(report_date: :desc).first
    (last && [last.updated_at, day_range(last.report_date).end].min)..range.end
  end

  def human_subject(conversation, messages, human)
    return unless picked? || @setting.rates_humans?

    self.class::Subject.new(record: conversation, channel: 'conversation', handled_by: 'human', agent_id: human.sender_id,
                            conversation: conversation, lines: lines(messages))
  end

  def ai_subject(conversation, messages, replies)
    return unless picked? || @setting.rates_ai?

    bot = replies.find { |message| message.sender_type == 'AgentBot' }
    agent = bot && CrmAiAgent.find_by(account_id: @account.id, agent_bot_id: bot.sender_id)
    return if agent.nil?

    self.class::Subject.new(record: conversation, channel: 'conversation', handled_by: 'ai', crm_ai_agent: agent,
                            conversation: conversation, lines: lines(messages))
  end

  def day_messages(conversation, since)
    conversation.messages.where(created_at: day_range(since).begin..range.end, private: false, message_type: %i[incoming outgoing])
                .where.not(content: [nil, ''])
                .reorder(id: :desc).limit(HISTORY_LIMIT).to_a.reverse
  end
end
