# The numbers the Analista reads to answer a question: counts and averages of
# the account in a period, read only. No customer text, names of contacts,
# phone numbers or e-mails ever go in: only totals and the names the team gave
# (inboxes, people of the team, funnels, stages, AI agents).
#
# Emails are in the Webmail: conversations, messages, times and AI turns leave
# them out, like the Relatórios do by default (Reports::ChannelScope).
#
#   Crm::AiTeam::AnalystData.new(account, period).build # => Hash
class Crm::AiTeam::AnalystData
  TOP = 8

  def initialize(account, period)
    @account = account
    @period = period
    @range = period.range
  end

  def build
    {
      period: { key: @period.key, label: @period.label, from: @range.begin.to_date.iso8601, to: @range.end.to_date.iso8601,
                timezone: Crm::AiTeam.timezone(@account).name },
      conversations: conversations,
      messages: messages,
      response_times: response_times,
      team: team,
      inboxes: inboxes,
      contacts: { new: @account.contacts.where(created_at: @range).count },
      leads: leads,
      funnels: funnels,
      ai: ai
    }
  end

  private

  def conversations
    scope = channels(@account.conversations)
    {
      created: scope.where(created_at: @range).count,
      created_previous_period: scope.where(created_at: @period.previous_range).count,
      resolved: resolved_events.count,
      open_now: scope.open.count,
      pending_now: scope.pending.count,
      unassigned_open_now: scope.open.where(assignee_id: nil).count,
      waiting_reply_now: scope.open.where.not(waiting_since: nil).count
    }
  end

  def messages
    scope = channels(@account.messages).where(created_at: @range, private: false)
    { received: scope.incoming.count, sent: scope.outgoing.count }
  end

  def response_times
    first = events('first_response').average(:value)
    resolution = events('conversation_resolved').average(:value)
    { first_response_avg_minutes: minutes(first), resolution_avg_minutes: minutes(resolution) }
  end

  def team
    names = @account.users.pluck(:id, :name).to_h
    resolved_events.where.not(user_id: nil).group(:user_id).count.sort_by { |_id, count| -count }.first(TOP).map do |user_id, count|
      { name: names[user_id] || '?', resolved: count }
    end
  end

  def inboxes
    names = @account.inboxes.pluck(:id, :name).to_h
    channels(@account.conversations).where(created_at: @range).group(:inbox_id).count.sort_by { |_id, count| -count }.first(TOP).map do |id, count|
      { name: names[id] || '?', conversations: count }
    end
  end

  def leads
    marks = CrmLeadMark.where(account_id: @account.id)
    active = marks.where(active: true)
    {
      new: marks.where(marked_at: @range).count,
      new_previous_period: marks.where(marked_at: @period.previous_range).count,
      by_status_now: active.group(:status).count,
      by_temperature_now: active.where.not(temperature: nil).group(:temperature).count,
      became_customers: active.where(status: 'customer', status_changed_at: @range).count,
      lost: active.where(status: 'lost', status_changed_at: @range).count,
      by_origin: marks.where(marked_at: @range).group(:origin).count
    }
  end

  def funnels
    CrmFunnel.where(account_id: @account.id).order(:id).limit(TOP).map { |funnel| funnel_numbers(funnel) }
  end

  def funnel_numbers(funnel)
    stages = CrmFunnelStage.where(funnel_id: funnel.id).order(:position).to_a
    tasks = CrmTask.where(funnel_id: funnel.id)
    won = tasks.where(stage_id: stages.select(&:won?).map(&:id), stage_entered_at: @range)
    {
      name: funnel.name,
      open_cards_by_stage: open_by_stage(stages, tasks),
      won: won.count,
      won_value: (won.sum(:value_cents).to_i / 100.0).round(2),
      lost: tasks.where(stage_id: stages.select(&:lost?).map(&:id), stage_entered_at: @range).count,
      new_cards: tasks.where(created_at: @range).count
    }
  end

  def open_by_stage(stages, tasks)
    counts = tasks.where(closed_at: nil).group(:stage_id).count
    stages.reject { |stage| stage.won? || stage.lost? }.to_h { |stage| [stage.name, counts[stage.id].to_i] }
  end

  def ai
    runs = channels(CrmAiRun.where(account_id: @account.id, created_at: @range))
    {
      turns: runs.count,
      by_outcome: runs.group(:outcome).count,
      handoffs: channels(CrmAiHandoff.where(account_id: @account.id, created_at: @range)).count,
      cost_usd: (CrmAiUsage.where(account_id: @account.id, created_at: @range).sum(:cost_cents).to_d / 100).round(2).to_f
    }
  end

  def resolved_events
    events('conversation_resolved')
  end

  def events(name)
    channels(ReportingEvent.where(account_id: @account.id, name: name, created_at: @range))
  end

  def channels(relation)
    Reports::ChannelScope.filter(relation, account: @account, mode: Reports::ChannelScope::DEFAULT_MODE)
  end

  def minutes(seconds)
    seconds && (seconds.to_f / 60).round(1)
  end
end
