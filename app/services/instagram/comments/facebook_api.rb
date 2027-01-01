# A Facebook page. Reading asks for the permissions pages_read_engagement and pages_read_user_content; answering, hiding and
# deleting, for pages_manage_engagement.
# https://developers.facebook.com/docs/graph-api/reference/comment
class Instagram::Comments::FacebookApi < Instagram::Comments::Api
  POST_FIELDS = 'id,message,story,created_time,full_picture,permalink_url,attachments{media_type},' \
                'comments.filter(stream).limit(0).summary(true)'.freeze
  COMMENT_FIELDS = 'id,message,from,created_time,is_hidden,like_count,permalink_url,parent{id}'.freeze
  MEDIA_TYPES = { 'photo' => 'IMAGE', 'album' => 'CAROUSEL_ALBUM', 'video' => 'VIDEO' }.freeze
  VERBS = { 'add' => :add, 'edit' => :edit, 'edited' => :edit, 'remove' => :remove, 'hide' => :hide, 'unhide' => :unhide }.freeze

  def account_id
    channel.page_id
  end

  # The names of people are not unique there: only the id tells who wrote it.
  def account_name
    nil
  end

  # What people know the account by.
  def account_label
    channel.provider_name.presence
  end

  def from_account?(comment)
    comment.from_external_id == account_id
  end

  # Facebook does not take an answer below every reply: then it goes to the comment that started the thread.
  def reply(comment, text)
    post_reply(comment.external_id, text)
  rescue Instagram::GraphClient::Error => e
    raise unless e.kind == :refused && comment.parent_external_id

    post_reply(comment.parent_external_id, text)
  end

  def hide(comment_id, hidden)
    client.post(comment_id, is_hidden: hidden)
  end

  # A change of the webhook field `feed`, which also tells about posts and reactions (nil).
  # https://developers.facebook.com/docs/graph-api/webhooks/reference/page/#feed
  def event(change, time)
    value = change[:value]
    verb = VERBS[value[:verb]]
    return if verb.nil? || value[:item] != 'comment'

    {
      verb: verb, post: { external_id: value[:post_id] },
      comment: {
        external_id: value[:comment_id], parent_external_id: (value[:parent_id].presence unless value[:parent_id] == value[:post_id]),
        text: value[:message], from_external_id: value.dig(:from, :id), username: value.dig(:from, :name),
        commented_at: Time.zone.at((value[:created_time] || time).to_i), ad_external_id: value[:ad_id].presence
      }
    }
  end

  private

  def posts_path
    "#{account_id}/posts"
  end

  def comments_query
    replies = "comments.limit(#{COMMENTS_PER_PAGE})"
    { fields: "#{COMMENT_FIELDS},#{replies}{#{COMMENT_FIELDS},#{replies}{#{COMMENT_FIELDS}}}", order: 'reverse_chronological' }
  end

  def post_reply(comment_id, text)
    client.post("#{comment_id}/comments", message: text)['id']
  end

  def thread(comment)
    [comment_attributes(comment), *replies_of(comment).map { |reply| comment_attributes(reply).merge(parent_external_id: comment['id']) }]
  end

  # Replies may have replies of their own: here a thread has a single level.
  def replies_of(comment)
    Array(comment.dig('comments', 'data')).flat_map { |reply| [reply, *replies_of(reply)] }
  end

  def post_attributes(post)
    {
      external_id: post['id'], caption: post['message'] || post['story'], permalink: post['permalink_url'], thumbnail_url: post['full_picture'],
      media_type: MEDIA_TYPES[post.dig('attachments', 'data', 0, 'media_type')], posted_at: post['created_time'],
      comments_count: post.dig('comments', 'summary', 'total_count')
    }
  end

  def comment_attributes(comment)
    {
      external_id: comment['id'], parent_external_id: comment.dig('parent', 'id'), text: comment['message'], hidden: comment['is_hidden'],
      from_external_id: comment.dig('from', 'id'), username: comment.dig('from', 'name'), commented_at: comment['created_time'],
      like_count: comment['like_count'], permalink: comment['permalink_url']
    }
  end
end
