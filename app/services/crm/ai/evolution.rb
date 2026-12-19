# Evolução da IA: where the CRM AI agents failed and how they are doing in a
# period compared with the period of the same length right before it. Read
# only, from the tables that already keep the history (crm_ai_usages and
# crm_ai_handoffs). Nothing new is stored.
#
#   replies   agent calls that worked (feature agent, status ok)
#   errors    agent calls that failed (feature agent, status error)
#   blocked   agent calls stopped before reaching the provider (budget, AI off, no key)
#   handoffs  conversations the agent passed to a person, by reason
#
# Agent calls are recorded by Crm::Ai::Client with the agent as source
# (source_type 'CrmAiAgent', source_id = agent id).
class Crm::Ai::Evolution
  PERIODS = [7, 30, 90].freeze
  DEFAULT_DAYS = 30
  FAILURES_LIMIT = 50
  SUMMARY_LIMIT = 300
  AGENT_FEATURE = 'agent'.freeze
  AGENT_SOURCE = 'CrmAiAgent'.freeze

  def initialize(account, days: DEFAULT_DAYS, now: Time.current)
    @account = account
    @days = PERIODS.include?(days.to_i) ? days.to_i : DEFAULT_DAYS
    @to = now
    @from = now - @days.days
  end

  attr_reader :days

  def summary
    { period: { days: @days, from: @from, to: @to }, agents: agents, failures: failures, errors_by_code: errors_by_code }
  end

  private

  def current_range
    @from..@to
  end

  def previous_range
    (@from - @days.days)...@from
  end

  def agent_records
    @agent_records ||= scoped(CrmAiAgent).order(:name, :id).to_a
  end

  def agents
    current = metrics(current_range)
    previous = metrics(previous_range)
    agent_records.map do |agent|
      { id: agent.id, name: agent.name, current: current[agent.id], previous: previous[agent.id] }
    end
  end

  # { agent_id => metrics } for every agent of the account, in 2 queries.
  def metrics(range)
    calls = agent_usages.where(created_at: range).group(:source_id, :status).count
    handoffs = scoped(CrmAiHandoff).where(created_at: range).where.not(crm_ai_agent_id: nil).group(:crm_ai_agent_id, :reason).count
    agent_records.to_h { |agent| [agent.id, agent_metrics(agent.id, calls, handoffs)] }
  end

  def agent_metrics(agent_id, calls, handoffs)
    by_status = calls.each_with_object(Hash.new(0)) { |((id, status), count), sum| sum[status] += count if id == agent_id }
    by_reason = CrmAiHandoff::AI_REASONS.index_with { |reason| handoffs[[agent_id, reason]].to_i }
    { replies: by_status['ok'], errors: by_status['error'], blocked: by_status.values_at(*CrmAiUsage::BLOCKED_STATUSES).sum,
      handoffs: by_reason.values.sum, handoffs_by_reason: by_reason }
  end

  def failures
    (handoff_failures + error_failures).sort_by { |item| [item[:created_at], item[:key]] }.reverse
                                       .first(FAILURES_LIMIT).map { |item| item.except(:key) }
  end

  def handoff_failures
    scoped(CrmAiHandoff).by_ai.where(created_at: current_range).where.not(reason: 'manual')
                        .includes(:crm_ai_agent, :conversation).recent_first.limit(FAILURES_LIMIT).map do |handoff|
      { key: "handoff-#{handoff.id}", kind: 'handoff', reason: handoff.reason, agent_name: handoff.crm_ai_agent&.name,
        conversation_display_id: handoff.conversation&.display_id, summary: handoff.summary&.truncate(SUMMARY_LIMIT),
        created_at: handoff.created_at }
    end
  end

  def error_failures
    usages = error_usages.includes(:conversation).recent_first.limit(FAILURES_LIMIT).to_a
    names = agent_names(usages)
    usages.map do |usage|
      { key: "error-#{usage.id}", kind: 'error', feature: usage.feature, error_code: usage.error_code,
        agent_name: (names[usage.source_id] if usage.source_type == AGENT_SOURCE),
        conversation_display_id: usage.conversation&.display_id, created_at: usage.created_at }
    end
  end

  # Names of the agents behind the failed calls, including agents of this
  # account that are not in the list anymore (one query).
  def agent_names(usages)
    ids = usages.select { |usage| usage.source_type == AGENT_SOURCE }.map(&:source_id).uniq
    return {} if ids.empty?

    scoped(CrmAiAgent).where(id: ids).pluck(:id, :name).to_h
  end

  def errors_by_code
    error_usages.group(:feature, :error_code).count
                .map { |(feature, error_code), count| { feature: feature, error_code: error_code, count: count } }
                .sort_by { |row| [-row[:count], row[:feature], row[:error_code].to_s] }
  end

  def error_usages
    scoped(CrmAiUsage).where(status: 'error', created_at: current_range)
  end

  def agent_usages
    scoped(CrmAiUsage).where(feature: AGENT_FEATURE, source_type: AGENT_SOURCE)
  end

  def scoped(model)
    model.where(account_id: @account.id)
  end
end
