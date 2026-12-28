# What the comments ask from the network of the inbox, in the same words for Instagram and for a Facebook page.
# The posts and the comments come as the attributes of InstagramPost and of InstagramComment.
#
#   channel.comments_api.comments('178...') # => [[{ external_id: '179...', text: 'Quanto custa?', ... }], next cursor or nil]
class Instagram::Comments::Api
  POSTS_PER_PAGE = 24
  COMMENTS_PER_PAGE = 50

  pattr_initialize :channel

  def posts(after: nil)
    data = client.get(posts_path, { fields: self.class::POST_FIELDS, limit: POSTS_PER_PAGE, after: after }.compact)
    [Array(data['data']).map { |post| post_attributes(post) }, next_cursor(data)]
  end

  def post(external_id)
    post_attributes(client.get(external_id, fields: self.class::POST_FIELDS))
  end

  # Each comment made on the post goes before its replies.
  def comments(post_id, after: nil)
    data = client.get("#{post_id}/comments", { **comments_query, limit: COMMENTS_PER_PAGE, after: after }.compact)
    [Array(data['data']).flat_map { |comment| thread(comment) }, next_cursor(data)]
  end

  def comment(external_id)
    comment_attributes(client.get(external_id, fields: self.class::COMMENT_FIELDS))
  end

  def private_reply(comment_id, message)
    client.post("#{account_id}/messages", recipient: { comment_id: comment_id }, message: message)
  end

  def exists?(external_id)
    client.get(external_id, fields: 'id').present?
  end

  def delete(comment_id)
    client.delete(comment_id)
  end

  private

  def client
    @client ||= Instagram::GraphClient.new(channel)
  end

  def next_cursor(data)
    data.dig('paging', 'cursors', 'after') if data.dig('paging', 'next')
  end
end
