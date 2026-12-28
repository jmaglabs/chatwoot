# The automations of the comments of Instagram for their pages.
module InstagramCommentAutomationPresenter
  FIELDS = %i[id name inbox_id all_posts post_ids match_type keywords once_per_post public_replies direct_text direct_buttons].freeze

  module_function

  # With how many comments each one answered and how many it could not.
  def list(automations)
    runs = InstagramCommentAutomationRun.where(automation_id: automations.map(&:id))
    done = runs.done.group(:automation_id).count
    failed = runs.failed.group(:automation_id).count
    automations.map do |automation|
      payload(automation).merge(done_count: done.fetch(automation.id, 0), failed_count: failed.fetch(automation.id, 0))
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
      id: run.id, status: run.status, error: (I18n.t("instagram_comments.automations.failures.#{run.error_code}") if run.error_code),
      created_at: run.created_at.to_i, direct_sent: run.direct_sent_at.present?, public_replied: run.public_replied_at.present?,
      conversation_id: run.conversation&.display_id, username: comment.username, text: comment.text,
      post: InstagramCommentPresenter.post_payload(comment.instagram_post)
    }
  end

  def payload(automation)
    automation.slice(*FIELDS).symbolize_keys.merge(enabled: automation.enabled_at.present?, inbox_name: automation.inbox.name)
  end
end
