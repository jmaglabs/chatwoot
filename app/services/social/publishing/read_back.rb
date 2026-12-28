# Brings what just went out to "Publicações", with its address there. The post is already out: nothing here may fail it.
class Social::Publishing::ReadBack
  pattr_initialize :target

  def perform
    post = known_post || newest_post
    target.update!(permalink: post.permalink) if post&.permalink
  rescue Instagram::GraphClient::Error => e
    Rails.logger.warn("[Social] target #{target.id} not read back: #{e.kind}")
  end

  private

  delegate :publication, to: :target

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
