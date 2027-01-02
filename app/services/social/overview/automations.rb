# What the automations of the comments did, for the administrators (the page "Automações").
#
#   total, active   the automations of the inboxes, and how many are turned on
#   runs            comments that an automation took in the period
#   directs, public_replies, conversations
#                   of those: private messages and public replies that went out, and conversations they opened
#   failed          of those: the ones that ended in a failure (not what was left to the team)
#   top             the automations that took the most comments in the period
#
# These are the numbers of the automations that exist: a deleted one took its runs with it.
class Social::Overview::Automations
  COLUMN = 'instagram_comment_automation_runs.created_at'.freeze
  TOP = 5

  def initialize(scope, span)
    @scope = scope
    @span = span
  end

  def perform
    total, active = automations.pick(Arel.sql('COUNT(*)'), Arel.sql('COUNT(enabled_at)'))
    return { total: total, active: active } if total.zero?

    { total: total, active: active, **totals, top: top }
  end

  private

  def automations
    InstagramCommentAutomation.where(account_id: @scope.account.id, inbox_id: @scope.inbox_ids)
  end

  def runs
    InstagramCommentAutomationRun.where(automation_id: automations.select(:id))
  end

  def totals
    failed = InstagramCommentAutomationRun.sanitize_sql(
      ['finished_at IS NOT NULL AND error_code IS NOT NULL AND error_code NOT IN (?)', InstagramCommentAutomationRun::TEAM_CODES]
    )
    @span.compare(runs, COLUMN, runs: ['COUNT(*)'], directs: ['COUNT(direct_sent_at)'], public_replies: ['COUNT(public_replied_at)'],
                                conversations: ['COUNT(conversation_id)'], failed: ['COUNT(*)', failed])
  end

  def top
    counts = runs.where(created_at: @span.current.times).group(:automation_id).order(Arel.sql('COUNT(*) DESC'), :automation_id).limit(TOP).count
    names = automations.where(id: counts.keys).pluck(:id, :name).to_h
    counts.map { |id, count| { id: id, name: names[id], runs: count } }
  end
end
