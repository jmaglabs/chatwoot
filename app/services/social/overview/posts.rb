# The posts of the profiles, made here or in the apps of the networks, as the pages "Comentários" and "Publicações" list
# them. The likes and comments are the ones each network told in the last reading.
#
#   published        posts of the period
#   likes, comments  on the posts of the period. Not every network tells the likes: `likes_known` is how many of the
#                    posts of the period have them
#   daily            posts per day and network
#   top              the posts of the period with the most likes and comments
class Social::Overview::Posts
  COLUMN = 'instagram_posts.posted_at'.freeze
  ENGAGEMENT = 'COALESCE(instagram_posts.like_count, 0) + instagram_posts.comments_count'.freeze
  TOP = 5
  CAPTION = 160

  def initialize(scope, span)
    @scope = scope
    @span = span
  end

  def perform
    { **totals, daily: daily, top: top }
  end

  private

  def posts
    InstagramPost.where(inbox_id: @scope.inbox_ids).where.not(posted_at: nil)
  end

  def in_period
    posts.where(posted_at: @span.current.times)
  end

  def totals
    found = @span.compare(posts, COLUMN, published: ['COUNT(*)'], likes: ['SUM(instagram_posts.like_count)'],
                                         comments: ['SUM(instagram_posts.comments_count)'],
                                         likes_known: ['COUNT(instagram_posts.like_count)'])
    found.transform_values! { |pair| pair.transform_values(&:to_i) }
    { **found.slice(:published, :likes, :comments), likes_known: found[:likes_known][:value] }
  end

  def daily
    day = @span.day(COLUMN)
    counts = in_period.group(day, :inbox_id).count
    @span.current.dates.map do |date|
      { date: date.iso8601, **inboxes_by_network.transform_values { |ids| ids.sum { |id| counts.fetch([date, id], 0) } } }
    end
  end

  # { instagram: [inbox ids], facebook: [...] }, only the networks the person has.
  def inboxes_by_network
    @inboxes_by_network ||= @scope.networks.keys.group_by { |id| @scope.networks[id].to_sym }
  end

  def top
    found = in_period.where("#{ENGAGEMENT} > 0").order(Arel.sql("#{ENGAGEMENT} DESC"), posted_at: :desc, id: :desc).limit(TOP)
    found.map do |post|
      InstagramCommentPresenter.post_payload(post).merge(caption: post.caption.to_s.truncate(CAPTION), network: @scope.networks[post.inbox_id])
    end
  end
end
