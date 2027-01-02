# Reads the posts of the inbox and their comments from the network, one page at a time: `after` is the cursor of the page
# before, and each method returns the cursor of the next one (nil at the end).
class Instagram::Comments::Reader
  pattr_initialize [:inbox!]

  # Posts with comments we have not read yet are read in the background, so "Todas as publicações" is complete too.
  # follow: false is for the reading made every few hours (Social::ProfileReading), which goes much further back than a
  # person does: it reads again only the comments already read here, and leaves the other posts to who opens them.
  def posts(after: nil, follow: true)
    items, after = api.posts(after: after)
    posts = items.map { |attributes| save_post(attributes) }
    posts.each { |post| Instagram::ReadCommentsJob.perform_later(post) if unread_comments?(post, follow) }
    [posts, after]
  end

  def comments(post, after: nil)
    first_page = after.nil?
    items, after = api.comments(post.external_id, after: after)
    recorder = Instagram::Comments::Recorder.new(post: post)
    items.each { |attributes| recorder.perform(attributes) }
    post.update!(comments_synced_at: Time.current) if first_page
    after
  end

  # The post of a comment that just came; without its details (an ad, or no answer) it is kept all the same.
  def find_post(attributes)
    inbox.instagram_posts.find_by(external_id: attributes[:external_id]) || save_post(api.post(attributes[:external_id]))
  rescue Instagram::GraphClient::Error
    save_post(attributes)
  end

  private

  def api
    @api ||= inbox.channel.comments_api
  end

  def unread_comments?(post, follow)
    return false unless post.comments_count.positive?

    post.comments_synced_at.nil? ? follow : post.saved_change_to_comments_count?
  end

  def save_post(attributes, retried: false)
    post = inbox.instagram_posts.find_or_initialize_by(external_id: attributes[:external_id])
    post.assign_attributes(attributes.compact)
    post.account_id = inbox.account_id
    post.save!
    post
  rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
    raise if retried

    save_post(attributes, retried: true)
  end
end
