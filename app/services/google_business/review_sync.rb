# Reads the reviews of the profiles an account uses.
#
# Quick reading: Google sends the last changed first, so it stops at the first
# page without news. Full reading: every page, once a day, when an administrator
# asks and after an error. It renews the copies (they last 30 days at most) and
# finds the reviews that left Google.
class GoogleBusiness::ReviewSync
  FULL_EVERY = 20.hours
  TIME_LIMIT = 10.minutes
  # Not seen by the full readings for longer than this: it left Google. More than
  # one day, because a review can move between two pages during one reading.
  GONE_AFTER = 36.hours
  # An old review that shows up late is no news.
  NEWS_WITHIN = 30.days

  def initialize(connection, full: false)
    @connection = connection
    @full = full
    @token = connection.refresh_token
    @client = GoogleBusiness::Client.new(@token, time_limit: TIME_LIMIT)
    @changes = 0
    @negatives = []
  end

  def perform
    return unless @connection.token_status == 'ok' && @connection.token_configured?

    check_profiles
    sync_profiles
    announce
  end

  private

  # After a new login, which may be of another Google account.
  def check_profiles
    selection = GoogleBusiness::ProfileSelection.new(@connection, client: @client)
    return selection.check if @connection.profiles_to_check?

    selection.identify if @connection.google_account_name.nil?
  rescue GoogleBusiness::Error => e
    refuse_login(e)
  end

  def sync_profiles
    # The one that waits the longest first: the time may end before the last one.
    profiles = @connection.profiles.reachable.order(GoogleBusinessProfile.arel_table[:reviews_synced_at].asc.nulls_first).to_a
    until profiles.empty? || !@connection.ready?
      error = sync(profiles.first)
      break stop(profiles, error) if error && !error.one_profile?

      profiles.shift
    end
  end

  # The error, if there was one.
  def sync(profile)
    first_time = profile.reviews_full_sync_at.nil?
    full = @full || first_time || profile.reviews_error.present? || profile.reviews_full_sync_at < FULL_EVERY.ago
    read(profile, full: full, announce: !first_time)
    nil
  rescue ActiveRecord::RecordNotFound
    # Somebody left the profile in the meantime.
    nil
  rescue GoogleBusiness::Error => e
    # Here the address is the one of the profile, not of a review.
    error = %i[review_gone review_refused].include?(e.reason) ? GoogleBusiness::Error.new(:reviews_denied) : e
    record_error([profile], error) if error.one_profile?
    error
  end

  def read(profile, full:, announce:)
    started_at = Time.current
    totals = {}
    @client.each_review_page(profile.google_path) do |page, asked_at|
      recorder = record(profile, page, asked_at)
      totals = { average_rating: page['averageRating'], total_review_count: page['totalReviewCount'] || 0 }
      @negatives.concat(recorder.new_negatives.select { |review| review.review_updated_at > NEWS_WITHIN.ago }) if announce
      full || recorder.changes.positive?
    end
    profile.update!(**totals, reviews_synced_at: started_at, reviews_error: nil)
    finish_full(profile, started_at) if full
  end

  def record(profile, page, asked_at)
    GoogleBusiness::ReviewRecorder.new(profile, read_at: asked_at).tap do |recorder|
      recorder.record(Array(page['reviews']))
      @changes += recorder.changes
    end
  end

  def finish_full(profile, started_at)
    profile.update!(reviews_full_sync_at: started_at)
    @changes += profile.reviews.where(synced_at: ...GONE_AFTER.ago).delete_all
  end

  # The login, the project or the limit of Google: no other profile would work now.
  def stop(profiles, error)
    record_error(profiles, error)
    refuse_login(error)
  end

  def record_error(profiles, error)
    @connection.profiles.where(id: profiles).find_each { |profile| profile.update!(reviews_error: error.message.truncate(255)) }
  end

  def refuse_login(error)
    @connection.refuse_token!(@token, error.message) if error.login?
  end

  # New negative reviews go to the open screens as a notice.
  def announce
    first = @negatives.max_by(&:review_updated_at)
    news = { negative: { count: @negatives.size, rating: first.rating, profile_title: first.google_business_profile.title } } if first
    GoogleBusinessReview.broadcast(@connection.account, **news.to_h) if news || @full || @changes.positive?
  end
end
