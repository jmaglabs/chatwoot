# Instagram, by the unified login.
# https://developers.facebook.com/docs/instagram-platform/instagram-graph-api/reference/ig-comment
class Instagram::Comments::InstagramApi < Instagram::Comments::Api
  POST_FIELDS = 'id,caption,media_type,media_product_type,media_url,thumbnail_url,permalink,timestamp,comments_count,like_count'.freeze
  COMMENT_FIELDS = 'id,text,username,from,timestamp,hidden,like_count,parent_id'.freeze

  def account_id
    channel.instagram_id
  end

  def account_name
    channel.provider_name
  end

  def account_label
    "@#{account_name}" if account_name.present?
  end

  # The id of the account may come as another one: its name is unique there.
  def from_account?(comment)
    comment.from_external_id == account_id || (account_name.present? && comment.username.to_s.casecmp?(account_name))
  end

  def reply(comment, text)
    client.post("#{comment.external_id}/replies", message: text)['id']
  end

  def hide(comment_id, hidden)
    client.post(comment_id, hide: hidden)
  end

  # A change of the webhook fields `comments` and `live_comments`: always something new.
  # https://developers.facebook.com/docs/instagram-platform/webhooks
  def event(change, time)
    value = change[:value]
    media = value[:media] || {}
    {
      verb: :add, post: { external_id: media[:id], product_type: media[:media_product_type] },
      comment: {
        external_id: value[:id] || value[:comment_id], parent_external_id: value[:parent_id].presence, text: value[:text],
        from_external_id: value.dig(:from, :id), username: value.dig(:from, :username), commented_at: Time.zone.at(time.to_i),
        live: (true if change[:field] == 'live_comments'),
        ad_external_id: media[:ad_id].presence, ad_title: media[:ad_title].presence&.truncate(255)
      }
    }
  end

  private

  def posts_path
    "#{account_id}/media"
  end

  def comments_query
    { fields: "#{COMMENT_FIELDS},replies.limit(#{COMMENTS_PER_PAGE}){#{COMMENT_FIELDS}}" }
  end

  def thread(comment)
    replies = Array(comment.dig('replies', 'data')).map { |reply| comment_attributes(reply).merge(parent_external_id: comment['id']) }
    [comment_attributes(comment), *replies]
  end

  def post_attributes(media)
    {
      external_id: media['id'], caption: media['caption'], media_type: media['media_type'], product_type: media['media_product_type'],
      permalink: media['permalink'], thumbnail_url: media['thumbnail_url'] || (media['media_url'] unless media['media_type'] == 'VIDEO'),
      posted_at: media['timestamp'], comments_count: media['comments_count'], like_count: media['like_count']
    }
  end

  def comment_attributes(comment)
    {
      external_id: comment['id'], parent_external_id: comment['parent_id'], text: comment['text'], hidden: comment['hidden'],
      from_external_id: comment.dig('from', 'id'), username: comment['username'] || comment.dig('from', 'username'),
      commented_at: comment['timestamp'], like_count: comment['like_count']
    }
  end
end
