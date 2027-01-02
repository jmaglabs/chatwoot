# What was made here ("Publicações" and "Stories"), for who manages the networks. The posts that went to Instagram and
# Facebook are also among Social::Overview::Posts; the stories and what went to Google Business are only here.
#
#   any          whether anything was ever made here: without it the page only invites to the first one
#   waiting      right now, for posts and for stories: scheduled (or going out), drafts and failed
#   next         the next ones to go out
#   made         posts and stories that went out in the period, to at least one network
#   story_rules  the automatic stories, and how many are turned on
#   files        photos and videos of the library
class Social::Overview::Publications
  KINDS = { posts: SocialPublication::POST, stories: SocialPublication::STORY }.freeze
  WAITING = { scheduled: %w[scheduled publishing], drafts: %w[draft], failed: %w[failed] }.freeze
  NEXT = 3
  CAPTION = 160

  def initialize(scope, span)
    @scope = scope
    @span = span
  end

  def perform
    { any: publications.exists?, waiting: waiting, next: upcoming, made: made, story_rules: story_rules,
      files: @scope.account.social_media_files.count }
  end

  private

  def publications
    @publications ||= @scope.publications
  end

  def waiting
    counts = publications.pending.group(:kind, :status).count
    KINDS.transform_values do |kind|
      WAITING.transform_values { |statuses| statuses.sum { |status| counts.fetch([kind, status], 0) } }
    end
  end

  # What is going out now has no time, and comes first.
  def upcoming
    found = publications.where(status: WAITING[:scheduled]).includes(targets: :inbox)
                        .order(SocialPublication.arel_table[:scheduled_at].asc.nulls_first, :id).limit(NEXT)
    found.map { |publication| SocialPresenter.use(publication).merge(caption: publication.caption.to_s.truncate(CAPTION)) }
  end

  # Read from the networks of the person (Scope#own_targets), so that only the posts of the period are looked at.
  def made
    sent = publications.joins(:targets).merge(@scope.own_targets)
    @span.compare(sent, 'social_publication_targets.published_at', KINDS.transform_values do |kind|
      ['COUNT(DISTINCT social_publication_targets.publication_id)', SocialPublication.sanitize_sql(['social_publications.kind = ?', kind])]
    end)
  end

  # Only the ones whose networks the person works with, as in the page.
  def story_rules
    others = SocialStoryRuleInbox.where.not(inbox_id: @scope.inbox_ids).select(:rule_id)
    rules = @scope.account.social_story_rules.where.not(id: others)
    total, active = rules.pick(Arel.sql('COUNT(*)'), Arel.sql('COUNT(*) FILTER (WHERE social_story_rules.active)'))
    { total: total, active: active }
  end
end
