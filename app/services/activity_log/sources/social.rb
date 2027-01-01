# Redes sociais: publications and stories, replies of the team to the comments and to the
# Google reviews, and what the automations replied.
class ActivityLog::Sources::Social < ActivityLog::Sources::Base
  ANSWERED = 'instagram_comment_automation_runs.public_replied_at IS NOT NULL OR instagram_comment_automation_runs.direct_sent_at IS NOT NULL'.freeze

  def all
    [publications, replies, automatic_replies, google_replies]
  end

  private

  def publications
    source('publication', scoped(SocialPublication), user: :created_by_id, includes: [:created_by, :story_rule]) do |publication|
      row("#{publication.kind}_created", person_or_automation(publication.created_by, publication.story_rule&.name),
          publication_id: publication.id, status: publication.status, scheduled_at: publication.scheduled_at)
    end
  end

  # The ones written in the app of the network come without author: they are in Comentários.
  def replies
    scope = scoped(InstagramComment).where(from_me: true).where.not(user_id: nil)
    source('comment_reply', scope, at: :commented_at, user: :user_id, nobody: nil, includes: [:user, { inbox: :channel }]) do |comment|
      row('comment_replied', person(comment.user), inbox_name: InstagramCommentPresenter.place(comment.inbox))
    end
  end

  # The AI wrote it, or it is one of the ready texts of the automation.
  def automatic_replies
    authors = { ai: ->(scope, id) { id ? scope.none : scope.where.not(ai_reply: nil) }, automation: ->(scope, _id) { scope.where(ai_reply: nil) } }
    scope = scoped(InstagramCommentAutomationRun).where(approved_by_id: nil).where.not(finished_at: nil).where(ANSWERED)
    source('comment_automation', scope, at: :finished_at, who: authors, includes: [:automation, { instagram_comment: { inbox: :channel } }]) do |run|
      row('comment_automation', run.ai_reply ? ai : ActivityLog::Actor.automation,
          name: run.automation.name, inbox_name: InstagramCommentPresenter.place(run.instagram_comment.inbox))
    end
  end

  # confirmed: false when Google did not say whether it took it.
  def google_replies
    by_ai = ->(scope, id) { id ? scope.none : scope.where(kind: 'ai_replied') }
    source('google_review', scoped(GoogleBusinessReviewEvent), user: :user_id, nobody: nil, who: { ai: by_ai }, includes: [:user]) do |event|
      actor = event.kind == 'ai_replied' ? ai : person(event.user)
      row("google_review_#{event.kind}", actor, profile_title: event.profile_title, confirmed: event.confirmed)
    end
  end
end
