# Brings what just went out to "Publicações", with its address there (the posts of Google are read there every time). The post is
# already out: nothing here may fail it.
class Social::Publishing::ReadBack
  pattr_initialize :target

  def perform
    return if target.google?

    permalink = publication.story? ? story_permalink : (known_post || newest_post)&.permalink
    target.update!(permalink: permalink) if permalink
  rescue Instagram::GraphClient::Error => e
    Rails.logger.warn("[Social] target #{target.id} not read back: #{e.kind}")
  end

  private

  delegate :publication, to: :target

  # The stories are not among the posts, and their address works for one day.
  def story_permalink
    return if target.external_id.nil?

    client = Instagram::GraphClient.new(target.inbox.channel)
    target.instagram? ? client.get(target.external_id, fields: 'permalink')['permalink'] : facebook_story(client)['url']
  end

  def facebook_story(client)
    stories = client.get("#{target.inbox.channel.page_id}/stories", since: 1.hour.ago.to_i)['data'].to_a
    stories.find { |story| story['post_id'].to_s == target.external_id }.to_h
  end

  # A video of the page has an id of its own, which is not the one of the post.
  def known_post
    return if target.external_id.nil? || (!target.instagram? && target.child_ids.empty? && publication.files.any?)

    reader.find_post(external_id: target.external_id, caption: publication.caption, posted_at: target.published_at)
  end

  def newest_post
    posts, = reader.posts
    posts.find { |post| post.posted_at && post.posted_at > target.published_at - 1.hour && post.caption.to_s.strip == publication.caption.to_s.strip }
  end

  def reader
    @reader ||= Instagram::Comments::Reader.new(inbox: target.inbox)
  end
end
