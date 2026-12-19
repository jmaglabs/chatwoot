# Numbers of the "IA" report: what the CRM AI agents did with customers.
# Everything comes from rows the agents already leave behind:
#
#   conversations  conversations where an AI answer reached the customer in the
#                  period (crm_outbound_messages ai_agent, sent)
#   replies        customer messages the AI answered (one per customer message)
#   resolved_without_human
#                  of those conversations, the ones resolved now that never had a
#                  handoff nor a public reply from a person
#   handoffs       conversations passed to a person in the period, by reason,
#                  (handoff_rate only counts the ones the AI answered)
#                  how many a person attended and how long it took; open_now is
#                  every alert still waiting
#   actions        cards moved, cases opened, follow-ups started and stopped by
#                  the AI (CrmAiActionEvent, recorded since this report exists)
#   agents         the same per AI agent (first MAX_AGENTS by conversations)
#   daily          conversations, replies and handoffs per day
class Reports::AiOverview
  PERIODS = Reports::SalesOverview::PERIODS
  DEFAULT_PERIOD = Reports::SalesOverview::DEFAULT_PERIOD
  MAX_AGENTS = 20

  def initialize(account:, days: DEFAULT_PERIOD, time_zone: nil)
    @account = account
    @days = Reports::SalesOverview.period(days)
    @zone = ActiveSupport::TimeZone[time_zone.to_s] || ActiveSupport::TimeZone['UTC']
    @since = @days.days.ago
  end

  def perform
    {
      days: @days,
      since: @since.iso8601,
      agents_count: CrmAiAgent.where(account_id: @account.id).count,
      totals: totals,
      handoffs: handoffs,
      actions: CrmAiActionEvent::ACTIONS.index_with(0).merge(action_events.group(:action).count),
      agents: agent_rows,
      daily: daily
    }
  end

  private

  def totals
    conversations = answers.distinct.count(:conversation_id)
    resolved = resolved_without_human
    {
      conversations: conversations,
      replies: answers.distinct.count(:source_id),
      resolved_without_human: resolved,
      resolved_rate: percentage(resolved, conversations),
      handoff_rate: percentage(handed_off_answered, conversations)
    }
  end

  # Share of the conversations the AI answered that went to a person. Only
  # those conversations count, so a manual handoff or one where the AI never
  # answered (ai_unavailable, customer_asked) cannot push it above 100%.
  def handed_off_answered
    handoffs_since.where(conversation_id: answers.select(:conversation_id)).distinct.count(:conversation_id)
  end

  # Resolved, never handed off and never answered in public by a person.
  def resolved_without_human
    Conversation.where(account_id: @account.id, id: answers.select(:conversation_id), status: :resolved)
                .where.not(id: CrmAiHandoff.where(account_id: @account.id).select(:conversation_id))
                .where.not(id: human_replies.select(:conversation_id))
                .count
  end

  def human_replies
    Message.where(account_id: @account.id, message_type: :outgoing, private: false, sender_type: 'User')
  end

  def handoffs
    attended = handoffs_since.where.not(acknowledged_at: nil)
    wait = attended.average(Arel.sql('EXTRACT(EPOCH FROM (crm_ai_handoffs.acknowledged_at - crm_ai_handoffs.created_at))'))
    {
      total: handoffs_since.count,
      attended: attended.count,
      avg_time_to_attend: wait&.to_f&.round,
      open_now: CrmAiHandoff.by_ai.where(account_id: @account.id).alerts.count,
      by_reason: CrmAiHandoff::AI_REASONS.index_with(0).merge(handoffs_since.group(:reason).count)
    }
  end

  # Per AI agent, by the agent bot that sends its answers. A deleted agent no
  # longer has a name and is left out.
  def agent_rows
    agents = CrmAiAgent.where(account_id: @account.id).where.not(agent_bot_id: nil).pluck(:id, :name, :agent_bot_id)
    return [] if agents.empty?

    counts = agent_counts
    rows = agents.map { |id, name, bot_id| agent_row(counts, id, name, bot_id) }
    rows.select { |row| row.values_at(:conversations, :handoffs, :actions).any?(&:positive?) }
        .sort_by { |row| [-row[:conversations], row[:name].to_s.downcase, row[:id]] }.first(MAX_AGENTS)
  end

  # Answers are counted by the agent bot that sent them; handoffs and actions
  # by the AI agent.
  def agent_counts
    by_bot = answers.where(sender_type: 'AgentBot').group(:sender_id)
    { conversations: by_bot.distinct.count(:conversation_id), replies: by_bot.distinct.count(:source_id),
      handoffs: handoffs_since.group(:crm_ai_agent_id).count, actions: action_events.group(:crm_ai_agent_id).count }
  end

  def agent_row(counts, id, name, bot_id)
    { id: id, name: name, conversations: counts[:conversations].fetch(bot_id, 0), replies: counts[:replies].fetch(bot_id, 0),
      handoffs: counts[:handoffs].fetch(id, 0), actions: counts[:actions].fetch(id, 0) }
  end

  def daily
    first_day = @zone.today - (@days - 1)
    from = first_day.in_time_zone(@zone)
    by_day = answers_since(from).group(day_of('crm_outbound_messages.sent_at'))
    conversations = by_day.distinct.count(:conversation_id)
    replies = by_day.distinct.count(:source_id)
    handed = handoffs_from(from).group(day_of('crm_ai_handoffs.created_at')).count
    (first_day..@zone.today).map do |date|
      { date: date.iso8601, conversations: conversations.fetch(date, 0), replies: replies.fetch(date, 0),
        handoffs: handed.fetch(date, 0) }
    end
  end

  def day_of(column)
    Arel.sql(ActiveRecord::Base.sanitize_sql_array(["date(#{column} AT TIME ZONE 'UTC' AT TIME ZONE ?)", @zone.tzinfo.name]))
  end

  def answers
    @answers ||= answers_since(@since)
  end

  # AI answers that reached the customer (the handoff message is not one).
  def answers_since(from)
    CrmOutboundMessage.where(account_id: @account.id, source_type: Crm::AiAgents::OUTBOUND_SOURCE, status: :sent, sent_at: from..)
  end

  def handoffs_since
    @handoffs_since ||= handoffs_from(@since)
  end

  def handoffs_from(from)
    CrmAiHandoff.by_ai.where(account_id: @account.id, created_at: from..)
  end

  def action_events
    CrmAiActionEvent.where(account_id: @account.id, created_at: @since..)
  end

  def percentage(part, total)
    return nil if total.to_i.zero?

    (part.to_f * 100 / total).round(1)
  end
end
