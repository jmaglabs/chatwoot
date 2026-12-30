# https://developers.google.com/my-business/reference/rest/v4/accounts.locations.localPosts
# As on a page of Facebook, nothing stops a second post here: after a lost answer it only looks among the last ones of the profile,
# and what is not there is left to the person.
class Social::Publishing::Google < Social::Publishing::Network
  TIME_LIMIT = 90.seconds
  READ_TIMEOUT = 45
  # It looks at the post for some minutes before showing it.
  CHECK_AGAIN = 2.minutes

  # The photo and the login go first, so that they never fail while the post is on its way.
  def prepare
    raise Social::Publishing::Failure, 'disconnected' unless profile.working?

    photo_url
    ask(&:sign_in)
  end

  def ready?
    true
  end

  def publish
    ask { |google| google.create_post(profile.google_path, google_post.payload(photo_url: photo_url)) }['name'].presence
  end

  # The list does not say its order.
  def find_sent
    recent = ask { |google| google.posts(profile.google_path) }['localPosts'].to_a.select { |sent| since_the_call?(sent) }
    recent.find { |sent| google_post.same?(sent) }&.fetch('name', nil) || raise(Social::Publishing::Failure, 'unconfirmed')
  end

  def confirms?
    true
  end

  def check_again
    CHECK_AGAIN
  end

  # A post that Google has and is still looking at after PROCESSING_LIMIT counts as sent: "Publicações" of Google says how it is.
  def confirmed?
    sent = ask { |google| google.post(target.external_id) }
    raise Social::Publishing::Failure, 'google_rejected' if sent['state'] == 'REJECTED'

    keep(permalink: sent['searchUrl']) if sent['searchUrl'].present?
    sent['state'] == 'LIVE' || (sent['name'].present? && target.step_at < Social::Publishing::Runner::PROCESSING_LIMIT.ago)
  end

  private

  def profile
    target.google_business_profile
  end

  def google_post
    @google_post ||= Social::GooglePost.new(publication)
  end

  # The storage has errors of its own, and nothing went out yet: whatever fails is tried again.
  def photo_url
    return unless google_post.photo

    @photo_url ||= media_url(google_post.photo)
  rescue Social::Publishing::Failure
    raise
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: publication.account).capture_exception
    raise Social::Publishing::Failure.new('media_fetch', e.class.name)
  end

  def since_the_call?(sent)
    sent['createTime'].present? && Time.zone.parse(sent['createTime']) >= target.step_at - MARGIN
  end

  def ask
    keep
    connection = profile.google_business_connection
    @token ||= connection.refresh_token
    @google ||= GoogleBusiness::Client.new(@token, time_limit: TIME_LIMIT, read_timeout: READ_TIMEOUT)
    yield @google
  rescue GoogleBusiness::Error => e
    connection.refuse_token!(@token, e.message) if e.login?
    raise
  end
end
