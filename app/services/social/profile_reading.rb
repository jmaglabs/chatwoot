# The reading of one profile every few hours (Social::ReadProfileJob): its posts, with their likes and comments, as far
# back as the overview of the social networks looks. Without it the overview would count only the posts somebody saw
# in "Comentários" or in "Publicações", with the numbers of that day.
#
# What was read stays when the network stops answering halfway: the next reading goes on. A login the network refused
# already asked for the inbox to be connected again (Instagram::GraphClient).
class Social::ProfileReading
  # The longest period of the overview and the one before it.
  WINDOW = (2 * Crm::Ads::ReportPeriod::PRESETS.max).days
  # Where the reading of a profile that posts more than that stops.
  PAGES = 20

  pattr_initialize :inbox

  def perform
    read_posts
  rescue Instagram::GraphClient::Error => e
    Rails.logger.info("[Social] posts of inbox #{inbox.id} not read: #{e.kind}")
  end

  private

  # The pages come from the newest post to the oldest one.
  def read_posts
    since = WINDOW.ago
    reader = Instagram::Comments::Reader.new(inbox: inbox)
    after = nil
    PAGES.times do
      posts, after = reader.posts(after: after, follow: false)
      break if after.nil? || posts.all? { |post| post.posted_at && post.posted_at < since }
    end
  end
end
