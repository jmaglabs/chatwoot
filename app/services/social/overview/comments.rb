# Comments on the posts of Instagram and of the pages of Facebook, for who answers them (the page "Comentários").
#
#   awaiting, for_team, to_approve  right now: without an answer; of those, the ones the AI left to the team; and the
#                                   replies of the AI that wait for an OK. `inboxes` has the same per inbox
#   received, answered              comments of the public made in the period (hidden and deleted ones out), and how
#                                   many of those have an answer by now: a reply of the profile or a private message
#   response_seconds                the median time between the comment and its answer
#   answered_by                     who answered the ones of the period: an automation, the AI, or the team (here or in
#                                   the app of the network, which looks the same from here). An automation that was
#                                   deleted took its runs with it: what it answered counts as of the team from then on
#   by_network                      the comments received in the period per network
#   daily                           received and answered per day
#   hours                           [day of the week (0 is Sunday), hour, comments] of the period, in the time of the account
class Social::Overview::Comments
  COLUMN = 'instagram_comments.commented_at'.freeze
  ANSWERED = 'instagram_comments.answered_at IS NOT NULL'.freeze
  COUNTS = [Arel.sql('COUNT(*)'), Arel.sql("COUNT(*) FILTER (WHERE #{ANSWERED})")].freeze
  SECONDS = 'percentile_cont(0.5) WITHIN GROUP ' \
            '(ORDER BY EXTRACT(EPOCH FROM (instagram_comments.answered_at - instagram_comments.commented_at)))'.freeze
  RUNS = InstagramCommentAutomationRun.table_name
  BY_RUN = "(#{RUNS}.direct_sent_at IS NOT NULL OR #{RUNS}.public_replied_at IS NOT NULL)".freeze
  AI_RUN = "(#{RUNS}.ai_reply IS NOT NULL AND #{RUNS}.public_replied_at IS NOT NULL)".freeze
  # "Responder todos com IA" keeps no run: the comment says when the AI wrote, and has no note once the reply is out.
  # Rarely a person answers while the AI writes, and the answer counts as of the AI.
  AI_BATCH = "(NOT #{BY_RUN} AND instagram_comments.ai_tried_at IS NOT NULL AND instagram_comments.ai_note IS NULL)".freeze
  # An automation takes a comment after it was written. The day is for two clocks that do not agree.
  RUN_MARGIN = 1.day
  WAITING = %i[awaiting for_team to_approve].freeze

  def initialize(scope, span)
    @scope = scope
    @span = span
  end

  def perform
    { **waiting, **totals, **by_day_and_hour }
  end

  private

  def comments
    InstagramComment.kept.where(inbox_id: @scope.inbox_ids)
  end

  def received
    comments.where(from_me: false, hidden: false)
  end

  # The same lists as the tabs of the page.
  def waiting
    inboxes = waiting_by_inbox
    { **WAITING.index_with { |list| inboxes.sum { |inbox| inbox[list] } }, inboxes: inboxes }
  end

  # What waits is read once, for the two counts of it.
  def waiting_by_inbox
    left = Arel.sql("COUNT(*) FILTER (WHERE #{InstagramComment.left_to_person})")
    counts = comments.awaiting_reply.group(:inbox_id).pluck(:inbox_id, Arel.sql('COUNT(*)'), left).to_h { |id, *found| [id, found] }
    approvals = to_approve
    @scope.inbox_ids.map do |id|
      awaiting, for_team = counts.fetch(id, [0, 0])
      { id: id, awaiting: awaiting, for_team: for_team, to_approve: approvals.fetch(id, 0) }
    end
  end

  # From the replies of the account that wait, which are few, to their comments.
  def to_approve
    InstagramCommentAutomationRun.to_approve.where(account_id: @scope.account.id, instagram_comments: { inbox_id: @scope.inbox_ids })
                                 .group('instagram_comments.inbox_id').count
  end

  def totals
    found = @span.compare(with_runs, COLUMN,
                          received: ['COUNT(*)'], answered: ['COUNT(*)', ANSWERED], response_seconds: [SECONDS, ANSWERED],
                          automation: ['COUNT(*)', "#{ANSWERED} AND #{BY_RUN} AND NOT #{AI_RUN}"],
                          ai: ['COUNT(*)', "#{ANSWERED} AND (#{AI_RUN} OR #{AI_BATCH})"])
    automation, ai = found.values_at(:automation, :ai).pluck(:value)
    {
      **found.slice(:received, :answered),
      response_seconds: found[:response_seconds].transform_values { |seconds| seconds&.round },
      answered_by: { team: found[:answered][:value] - automation - ai, automation: automation, ai: ai }
    }
  end

  # Each comment with its run, if it has one. Said this way only the runs that can be of these comments are read:
  # the ones of the automations of these inboxes (an automation only takes comments of its inbox), since the first day.
  def with_runs
    automations = InstagramCommentAutomation.where(account_id: @scope.account.id, inbox_id: @scope.inbox_ids).ids
    received.joins(InstagramComment.sanitize_sql_array([<<~SQL.squish, automations, @span.both.begin - RUN_MARGIN]))
      LEFT OUTER JOIN #{RUNS} ON #{RUNS}.instagram_comment_id = instagram_comments.id
        AND #{RUNS}.automation_id IN (?) AND #{RUNS}.created_at >= ?
    SQL
  end

  # The period is read once, and counted in two ways at the same time: per day and inbox, and per day of the week and
  # hour. A row is [day, inbox, day of the week, hour, comments, answered], with the first two or the next two empty.
  def by_day_and_hour
    day = @span.day(COLUMN)
    weekday, hour = %w[DOW HOUR].map { |part| Arel.sql("EXTRACT(#{part} FROM #{@span.local(COLUMN)})::int") }
    rows = received.where(commented_at: @span.current.times)
                   .group(Arel.sql("GROUPING SETS ((#{day}, instagram_comments.inbox_id), (#{weekday}, #{hour}))"))
                   .pluck(day, :inbox_id, weekday, hour, *COUNTS)
    days, hours = rows.partition { |row| row[1] }
    { by_network: by_network(days), daily: daily(days), hours: hours.map { |row| row.slice(2, 3) }.sort }
  end

  def by_network(rows)
    counted = rows.group_by { |row| @scope.networks[row[1]] }.transform_values { |list| list.sum { |row| row[4] } }
    @scope.networks.values.uniq.index_with { |network| counted.fetch(network, 0) }
  end

  def daily(rows)
    days = rows.group_by(&:first)
    @span.current.dates.map do |date|
      { date: date.iso8601, received: days.fetch(date, []).sum { |row| row[4] }, answered: days.fetch(date, []).sum { |row| row[5] } }
    end
  end
end
