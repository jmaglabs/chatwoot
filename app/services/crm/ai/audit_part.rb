# The audit part of a reading of the Curador e Auditor (Crm::Ai::SelfLearning):
# when the audit is on and has criteria, a conversation the Curador reads is
# rated in the same call, on the latest day before today with a public reply of
# a person or of an AI agent. Today is left to the daily audit, which rates the
# whole day. Only what the daily audit would rate (its inboxes, its statuses and who it rates)
# and not rated on that day yet (Crm::Ai::AuditSubjects), so nothing is rated twice.
# A conversation where the customer never wrote has nothing to rate: it is saved as
# 'no_customer' and only read to learn.
#
#   part = Crm::Ai::AuditPart.new(account)
#   target = part.for(conversation)          # => nil, or a Target (subject and day)
#   part.keep(target, result, run: run)      # => instruction suggestions created (0 or 1)
#   part.rate(conversation, run: run)        # => a call that only rates it (a SelfLearning::Outcome)
class Crm::Ai::AuditPart
  Target = Struct.new(:subject, :date)

  def initialize(account, now: Time.current)
    @account = account
    @now = now
  end

  def on?
    return @on if defined?(@on)

    @on = setting.persisted? && setting.enabled? && criteria.any?
  end

  def prompt
    @prompt ||= Crm::Ai::AuditPrompt.new(criteria, instructions: CrmAiTeamAgent.instructions_section(@account, CrmAiTeamAgent::AUDITOR))
  end

  def for(conversation, run: nil)
    return unless on?

    date = last_reply_date(conversation)
    return if date.nil?

    subject = Crm::Ai::AuditSubjects.new(@account, setting, date, only: [conversation.id], follow_setting: true).conversations.first
    return if subject.nil? || subject.lines.blank?
    return Target.new(subject, date) if subject.customer?

    Crm::Ai::DailyAudit.new(@account, date: date, now: @now).keep_no_customer(subject, run: run)
    nil
  end

  # Answered and not finished yet: the audit reads them when they are (CrmAiAuditWait).
  def waiting_conversation_ids
    return [] unless on? && setting.rates_humans?

    waits = CrmAiAuditWait.where(account_id: @account.id)
    waits = waits.joins(:conversation).where(conversations: { inbox_id: setting.inbox_ids }) if setting.inbox_ids.present?
    waits.select(:conversation_id)
  end

  # limit: the most tokens the answer could have.
  def keep(target, result, run: nil, limit: Crm::Ai::CuratorAuditPrompt::MAX_TOKENS)
    Crm::Ai::DailyAudit.new(@account, date: target.date, now: @now).keep(target.subject, result, run: run, limit: limit)
  end

  # A reading of a period that only rates: the call of the daily audit, for this
  # conversation, that may also find what is left to do in it (Crm::Ai::PendingPart).
  def rate(conversation, run: nil)
    outcome = Crm::Ai::SelfLearning::Outcome
    target = self.for(conversation, run: run)
    return outcome.new(:skipped, 0, nil) if target.nil?

    pending = Crm::Ai::PendingPart.for(run, conversation)
    result, suggested = Crm::Ai::DailyAudit.new(@account, date: target.date, now: @now).rate_one(target.subject, run: run, pending: pending)
    return outcome.new(:stop, 0, result.problem) if result.stops_reading?

    pending&.keep(result)
    outcome.new(result.ok? ? :ok : :skipped, suggested, result.problem)
  end

  private

  def setting
    @setting ||= CrmAiAuditSetting.for(@account)
  end

  def criteria
    @criteria ||= CrmAiAuditCriterion.where(account_id: @account.id).active.ordered.to_a
  end

  def zone
    @zone ||= ActiveSupport::TimeZone[Crm::Ai::Budget.timezone_for(@account)]
  end

  def last_reply_date(conversation)
    today = @now.in_time_zone(zone).beginning_of_day
    Message.where(account_id: @account.id, conversation_id: conversation.id, message_type: :outgoing, private: false,
                  sender_type: %w[User AgentBot], created_at: ...today)
           .maximum(:created_at)&.in_time_zone(zone)&.to_date
  end
end
