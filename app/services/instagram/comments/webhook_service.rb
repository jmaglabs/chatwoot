# What the webhook told about a comment. A new one is kept here, shown to the team and answered by the automation that fits
# it, if there is one turned on. A Facebook page also tells when a comment is changed, hidden or deleted there.
class Instagram::Comments::WebhookService
  FIELDS = %w[comments live_comments].freeze

  pattr_initialize [:channel!, :change!, :time!]

  def perform
    return if event.nil? || comment_id.blank?
    return change_comment unless event[:verb] == :add
    return if event[:post][:external_id].blank?

    keep(Instagram::Comments::Reader.new(inbox: inbox).find_post(event[:post]))
    answer_automatically
  end

  private

  delegate :inbox, to: :channel

  def api
    @api ||= channel.comments_api
  end

  def event
    @event ||= api.event(change, time)
  end

  def attributes
    event[:comment]
  end

  def comment_id
    attributes[:external_id]
  end

  def keep(post)
    if inbox.instagram_comments.exists?(external_id: comment_id)
      record(post, attributes.except(:commented_at))
    else
      record_new(post)
    end
    InstagramComment.broadcast(inbox, post.id)
  end

  def change_comment
    comment = inbox.instagram_comments.kept.find_by(external_id: comment_id)
    return if comment.nil?
    return Instagram::Comments::ModerationService.new(comment: comment).forget if event[:verb] == :remove

    update(comment)
    InstagramComment.broadcast(inbox, comment.instagram_post_id)
  end

  def update(comment)
    return comment.update!(hidden: event[:verb] == :hide) unless event[:verb] == :edit

    comment.update!(text: attributes[:text]) unless comment.anonymized?
  end

  def answer_automatically
    return unless InstagramCommentAutomation.enabled.exists?(inbox_id: inbox.id)

    Instagram::CommentAutomationJob.perform_later(inbox.instagram_comments.find_by!(external_id: comment_id))
  end

  def record(post, attributes)
    Instagram::Comments::Recorder.new(post: post).perform(attributes)
  end

  def record_new(post)
    known = keep_parent(post, attributes[:parent_external_id])
    comment = record(post, known ? attributes : attributes.except(:parent_external_id))
    count(post) unless comment.deleted_at
  end

  # A post read just now came with this comment already in its count.
  def count(post)
    return if post.previously_new_record? && post.comments_count.positive?

    post.increment!(:comments_count) # rubocop:disable Rails/SkipsModelValidations
  end

  # A reply to a comment made before we followed them: without its parent it would not show in any thread.
  def keep_parent(post, parent_id)
    return true if parent_id.blank? || inbox.instagram_comments.exists?(external_id: parent_id)

    parent = api.comment(parent_id)
    known = keep_parent(post, parent[:parent_external_id])
    record(post, known ? parent : parent.except(:parent_external_id))
  rescue Instagram::GraphClient::Error
    false
  end
end
