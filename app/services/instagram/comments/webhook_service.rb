# A comment told by the webhook (fields `comments` and `live_comments`). It is kept here, shown to the
# team and answered by the automation that fits it, if there is one turned on.
# https://developers.facebook.com/docs/instagram-platform/webhooks
class Instagram::Comments::WebhookService
  FIELDS = %w[comments live_comments].freeze

  pattr_initialize [:channel!, :change!, :time!]

  def perform
    return if external_id.blank? || media[:id].blank?

    keep(reader.find_post(media[:id], product_type: media[:media_product_type]))
    answer_automatically
  end

  private

  delegate :inbox, to: :channel

  def keep(post)
    if inbox.instagram_comments.exists?(external_id: external_id)
      record(post, attributes.except(:commented_at))
    else
      record_new(post)
    end
    InstagramComment.broadcast(inbox, post.id)
  end

  def value
    change[:value]
  end

  def media
    value[:media] || {}
  end

  def answer_automatically
    return unless InstagramCommentAutomation.enabled.exists?(inbox_id: inbox.id)

    Instagram::CommentAutomationJob.perform_later(inbox.instagram_comments.find_by!(external_id: external_id))
  end

  def record(post, attributes)
    Instagram::Comments::Recorder.new(post: post).perform(attributes)
  end

  def record_new(post)
    keep_parent(post)
    comment = record(post, attributes)
    count(post) unless comment.deleted_at
  end

  # A post read just now came with this comment already in its count.
  def count(post)
    return if post.previously_new_record? && post.comments_count.positive?

    post.increment!(:comments_count) # rubocop:disable Rails/SkipsModelValidations
  end

  def external_id
    value[:id] || value[:comment_id]
  end

  def reader
    @reader ||= Instagram::Comments::Reader.new(inbox: inbox)
  end

  # A reply to a comment made before we followed them: without its parent it would not show in any thread.
  def keep_parent(post)
    parent_id = value[:parent_id]
    return if parent_id.blank? || inbox.instagram_comments.exists?(external_id: parent_id)

    record(post, reader.comment(parent_id))
  rescue Instagram::GraphClient::Error
    @parent_unknown = true
  end

  def attributes
    {
      external_id: external_id, parent_external_id: (value[:parent_id].presence unless @parent_unknown), text: value[:text],
      from_external_id: value.dig(:from, :id), username: value.dig(:from, :username), live: (true if change[:field] == 'live_comments'),
      commented_at: Time.zone.at(time.to_i), ad_external_id: media[:ad_id].presence, ad_title: media[:ad_title].presence&.truncate(255)
    }
  end
end
