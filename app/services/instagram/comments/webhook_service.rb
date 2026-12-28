# A comment told by the webhook (fields `comments` and `live_comments`). It is only kept here and shown to the team:
# nothing is answered.
# https://developers.facebook.com/docs/instagram-platform/webhooks
class Instagram::Comments::WebhookService
  FIELDS = %w[comments live_comments].freeze

  pattr_initialize [:channel!, :change!, :time!]

  def perform
    return if external_id.blank? || media[:id].blank?

    post = reader.find_post(media[:id], product_type: media[:media_product_type])
    if inbox.instagram_comments.exists?(external_id: external_id)
      record(post, attributes.except(:commented_at))
    else
      keep_parent(post)
      record(post, attributes)
      post.increment!(:comments_count) # rubocop:disable Rails/SkipsModelValidations
    end
    InstagramComment.broadcast(inbox, post.id)
  end

  private

  delegate :inbox, to: :channel

  def value
    change[:value]
  end

  def media
    value[:media] || {}
  end

  def record(post, attributes)
    Instagram::Comments::Recorder.new(post: post).perform(attributes)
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
      from_external_id: value.dig(:from, :id), username: value.dig(:from, :username), live: change[:field] == 'live_comments',
      commented_at: Time.zone.at(time.to_i)
    }
  end
end
