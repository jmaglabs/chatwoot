# Reads the posts of the inbox and their comments from Instagram, one page at a time: `after` is the cursor of the page
# before, and each method returns the cursor of the next one (nil at the end).
class Instagram::Comments::Reader
  POST_FIELDS = 'id,caption,media_type,media_product_type,media_url,thumbnail_url,permalink,timestamp,comments_count,like_count'.freeze
  COMMENT_FIELDS = 'id,text,username,from,timestamp,hidden,like_count,parent_id'.freeze
  POSTS_PER_PAGE = 24
  COMMENTS_PER_PAGE = 50

  pattr_initialize [:inbox!]

  # Posts with comments we have not read yet are read in the background, so "Todas as publicações" is complete too.
  def posts(after: nil)
    data = client.get("#{inbox.channel.instagram_id}/media", { fields: POST_FIELDS, limit: POSTS_PER_PAGE, after: after }.compact)
    posts = Array(data['data']).map { |media| save_post(media) }
    posts.each { |post| Instagram::ReadCommentsJob.perform_later(post) if unread_comments?(post) }
    [posts, next_cursor(data)]
  end

  def comments(post, after: nil)
    fields = "#{COMMENT_FIELDS},replies.limit(#{COMMENTS_PER_PAGE}){#{COMMENT_FIELDS}}"
    data = client.get("#{post.external_id}/comments", { fields: fields, limit: COMMENTS_PER_PAGE, after: after }.compact)
    Array(data['data']).each { |thread| save_thread(post, thread) }
    post.update!(comments_synced_at: Time.current) if after.nil?
    next_cursor(data)
  end

  # The post of a comment that just came; without its details (an ad, or Instagram did not answer) it is kept all the same.
  def find_post(external_id, product_type: nil)
    inbox.instagram_posts.find_by(external_id: external_id) || save_post(client.get(external_id, fields: POST_FIELDS))
  rescue Instagram::GraphClient::Error
    save_post({ 'id' => external_id, 'media_product_type' => product_type })
  end

  def comment(external_id)
    comment_attributes(client.get(external_id, fields: COMMENT_FIELDS))
  end

  private

  def client
    @client ||= Instagram::GraphClient.new(inbox.channel)
  end

  def next_cursor(data)
    data.dig('paging', 'cursors', 'after') if data.dig('paging', 'next')
  end

  def unread_comments?(post)
    post.comments_count.positive? && (post.comments_synced_at.nil? || post.saved_change_to_comments_count?)
  end

  def save_post(media, retried: false)
    post = inbox.instagram_posts.find_or_initialize_by(external_id: media['id'])
    post.assign_attributes(post_attributes(media).compact)
    post.account_id = inbox.account_id
    post.save!
    post
  rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
    raise if retried

    save_post(media, retried: true)
  end

  def post_attributes(media)
    {
      caption: media['caption'], media_type: media['media_type'], product_type: media['media_product_type'], permalink: media['permalink'],
      thumbnail_url: media['thumbnail_url'] || (media['media_url'] unless media['media_type'] == 'VIDEO'),
      posted_at: media['timestamp'], comments_count: media['comments_count'], like_count: media['like_count']
    }
  end

  def save_thread(post, thread)
    recorder = Instagram::Comments::Recorder.new(post: post)
    recorder.perform(comment_attributes(thread))
    Array(thread.dig('replies', 'data')).each do |reply|
      recorder.perform(comment_attributes(reply).merge(parent_external_id: thread['id']))
    end
  end

  def comment_attributes(comment)
    {
      external_id: comment['id'], parent_external_id: comment['parent_id'], text: comment['text'], hidden: comment['hidden'],
      from_external_id: comment.dig('from', 'id'), username: comment['username'] || comment.dig('from', 'username'),
      commented_at: comment['timestamp'], like_count: comment['like_count']
    }
  end
end
