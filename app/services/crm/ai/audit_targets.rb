# The conversations a reading of a period that only rates would read
# (Equipe de IA > Curador > Analisar período, with only Avaliar chosen): with a
# public reply before today of who the audit rates, in its inboxes and statuses, with the last
# activity in the period and still without a rating on the day of their last reply
# (the day Crm::Ai::AuditPart rates). The ones where the customer never wrote are left
# out (no_customer says how many): they have nothing to rate. Same use as Crm::Ai::SelfLearningTargets.
class Crm::Ai::AuditTargets < Crm::Ai::SelfLearningTargets
  # Left out, without an AI call.
  def no_customer
    @no_customer ||= Crm::Ai::CustomerSpeech.without(unrated).count
  end

  def scope
    Crm::Ai::CustomerSpeech.with(unrated)
  end

  private

  def unrated
    rows = @account.conversations.where(group_chat: false)
    rows = rows.where(last_activity_at: @range) if @range
    rows = rows.where(inbox_id: @inbox_ids) if @inbox_ids.any?
    rows = rows.where(inbox_id: setting.inbox_ids) if setting.inbox_ids.present?
    rows = rows.where(status: setting.conversation_statuses)
    rows.where("conversations.id IN (#{to_rate(rows)})")
  end

  # Of the last day with a reply of each conversation: who replied and whether it was rated.
  def to_rate(rows)
    ActiveRecord::Base.sanitize_sql([<<~SQL.squish, { type: Conversation.name, account: @account.id }])
      SELECT days.conversation_id FROM (#{last_days(rows).to_sql}) days
      WHERE #{rated_kinds} AND NOT EXISTS (
        SELECT 1 FROM crm_ai_audit_reviews reviews
        WHERE reviews.account_id = :account AND reviews.subject_type = :type AND reviews.subject_id = days.conversation_id
          AND days.day BETWEEN COALESCE(reviews.since, reviews.report_date) AND reviews.report_date AND reviews.reaudit_requested_at IS NULL AND reviews.status <> 'error'
      )
    SQL
  end

  # One row per conversation: its last day with a reply (account time zone).
  def last_days(rows)
    day = "DATE(messages.created_at AT TIME ZONE 'UTC' AT TIME ZONE #{ActiveRecord::Base.connection.quote(zone.tzinfo.name)})"
    Message.unscoped.where(account_id: @account.id, message_type: :outgoing, private: false, sender_type: %w[User AgentBot],
                           created_at: ...Time.current.in_time_zone(zone).beginning_of_day, conversation_id: rows.select(:id))
           .select("DISTINCT ON (messages.conversation_id) messages.conversation_id, #{day} AS day, #{answered_by}")
           .group(Arel.sql("messages.conversation_id, #{day}")).order(Arel.sql('messages.conversation_id, day DESC'))
  end

  def answered_by
    bots = CrmAiAgent.where(account_id: @account.id).where.not(agent_bot_id: nil).pluck(:agent_bot_id).map(&:to_i)
    ai = bots.any? ? "messages.sender_type = 'AgentBot' AND messages.sender_id IN (#{bots.join(',')})" : 'FALSE'
    "BOOL_OR(messages.sender_type = 'User') AS human, BOOL_OR(#{ai}) AS ai"
  end

  # As Crm::Ai::AuditSubjects: a day with a reply of a person is theirs.
  def rated_kinds
    kinds = [('days.human' if setting.rates_humans?), ('(days.ai AND NOT days.human)' if setting.rates_ai?)].compact
    "(#{kinds.join(' OR ')})"
  end

  def setting
    @setting ||= CrmAiAuditSetting.for(@account)
  end

  def zone
    @zone ||= ActiveSupport::TimeZone[Crm::Ai::Budget.timezone_for(@account)]
  end
end
