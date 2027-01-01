# The automations of the comments for their pages.
module InstagramCommentAutomationPresenter
  FIELDS = %i[id name inbox_id all_posts post_ids match_type keywords once_per_post public_replies direct_text direct_buttons
              ai_mode ai_instructions ai_daily_limit ai_human_topics].freeze

  module_function

  # With how many comments each one answered, how many it could not, and the replies of the AI waiting for someone.
  def list(automations)
    runs = InstagramCommentAutomationRun.where(automation_id: automations.map(&:id))
    counts = { done_count: runs.done, failed_count: runs.failed, to_approve_count: runs.to_approve }
             .transform_values { |scope| scope.group(:automation_id).count }
    automations.map do |automation|
      payload(automation).merge(counts.transform_values { |count| count.fetch(automation.id, 0) })
    end
  end

  # The chosen posts go along: they may be older than the ones the page lists.
  def detail(automation)
    posts = InstagramPost.where(id: automation.post_ids).newest
    payload(automation).merge(posts: posts.map { |post| InstagramCommentPresenter.post_payload(post) })
  end

  def run(run)
    comment = run.instagram_comment
    {
      id: run.id, status: run.status, error: failure(run.error_code), ai_reply: run.ai_reply,
      created_at: run.created_at.to_i, direct_sent: run.direct_sent_at.present?, public_replied: run.public_replied_at.present?,
      conversation_id: run.conversation&.display_id, username: comment.username, profile_url: comment.profile_url,
      url: comment.facebook_url, unnamed_by_facebook: comment.unnamed_by_facebook?, text: comment.text,
      post: InstagramCommentPresenter.post_payload(comment.instagram_post)
    }
  end

  def failure(code)
    I18n.t("instagram_comments.automations.failures.#{code}") if code
  end

  def payload(automation)
    automation.slice(*FIELDS).symbolize_keys.merge(
      enabled: automation.enabled_at.present?, inbox_name: InstagramCommentPresenter.place(automation.inbox)
    )
  end
end
