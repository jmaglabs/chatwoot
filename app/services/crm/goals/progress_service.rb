# Numbers of CRM > Metas for one month: what each seller won against their
# goals, plus the team total. A win is a card now in a won stage whose
# `closed_at` falls inside the month in the account timezone, credited to the
# card's assignee. Value sums `value_cents` (a card without value adds 0 to the
# value and 1 to the count). A card moved out of the won stage stops counting.
# `funnel` nil covers every funnel; `only_user` limits the seller rows to that
# person (agents see their own row and the team total). `funnel_ids` limits the
# wins to those funnels: an agent's "all funnels" means the funnels they can
# see, so the team total never shows wins of a funnel they are not part of
# (decision of 18/12/2026). Administrators pass nil and see everything.
class Crm::Goals::ProgressService
  def initialize(account:, month:, funnel: nil, only_user: nil, funnel_ids: nil)
    @account = account
    @funnel_ids = funnel_ids
    @month = month.beginning_of_month
    @funnel = funnel
    @only_user = only_user
  end

  def perform
    {
      month: @month.strftime('%Y-%m'), funnel_id: @funnel&.id, timezone: timezone,
      sellers: seller_rows, team: team_row
    }
  end

  private

  def timezone
    @timezone ||= CrmGoal.timezone_for(@account)
  end

  def period
    start = ActiveSupport::TimeZone[timezone].local(@month.year, @month.month, 1)
    start...start.next_month
  end

  def won_tasks
    scope = CrmTask.where(account_id: @account.id).won.where(closed_at: period)
    scope = scope.where(funnel_id: @funnel_ids) unless @funnel_ids.nil?
    @funnel ? scope.where(funnel_id: @funnel.id) : scope
  end

  # { assignee_id => [count, value_cents] }
  def totals_by_assignee
    @totals_by_assignee ||= won_tasks.group(:assignee_id)
                                     .pluck(:assignee_id, Arel.sql('COUNT(*)'), Arel.sql('COALESCE(SUM(crm_tasks.value_cents), 0)'))
                                     .to_h { |id, count, value| [id, [count.to_i, value.to_i]] }
  end

  def goals
    @goals ||= CrmGoal.where(account_id: @account.id, funnel_id: @funnel&.id).for_month(@month).to_a
  end

  def seller_rows
    sellers.map do |user|
      count, value = totals_by_assignee.fetch(user.id, [0, 0])
      row(count, value, goals.select { |goal| goal.user_id == user.id }).merge(user: user_data(user))
    end
  end

  # People with a goal or a win this month (or only the viewer), still in the account.
  def sellers
    ids = @only_user ? [@only_user.id] : (goals.filter_map(&:user_id) + totals_by_assignee.keys.compact).uniq
    @account.users.where(id: ids).order(:name, :id).to_a
  end

  def team_row
    count = totals_by_assignee.values.sum(&:first)
    value = totals_by_assignee.values.sum(&:last)
    row(count, value, goals.select { |goal| goal.user_id.nil? })
  end

  def row(count, value, row_goals)
    actual = { 'won_count' => count, 'won_value' => value }
    {
      won_count: count, won_value_cents: value,
      goals: CrmGoal::METRICS.index_with do |metric|
        goal = row_goals.find { |item| item.metric == metric }
        goal && { id: goal.id, target: goal.target, percent: percent(actual[metric], goal.target) }
      end
    }
  end

  def percent(actual, target)
    return 0 unless target.to_i.positive?

    (actual * 100) / target
  end

  def user_data(user)
    { id: user.id, name: user.name, available_name: user.available_name, thumbnail: user.avatar_url }
  end
end
