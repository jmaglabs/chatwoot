# The Google Business profiles a login reaches and which ones the account uses.
class GoogleBusiness::ProfileSelection
  # parts: a storefrontAddress of Google. Businesses that go to the customer have none.
  def self.address(parts)
    return if parts.blank?

    [*parts['addressLines'], parts['locality'], parts['administrativeArea']].compact_blank.join(', ').truncate(255).presence
  end

  # client: with more time than a request of the screen has, for a job.
  def initialize(connection, client: nil)
    @connection = connection
    @token = connection.refresh_token
    @client = client || GoogleBusiness::Client.new(@token)
  end

  # Every profile the login reaches, by title. An empty list: the Google login has no profile.
  #   connected: already works in this account, with this login or another
  #   known:     is in this account, but its login does not reach it now: adding it brings it to
  #              this login, with its settings and reviews
  #   taken:     is in use in another account of this installation
  def available
    here = GoogleBusinessProfile.includes(:google_business_connection)
                                .where(account_id: @connection.account_id, location_name: reachable.keys).index_by(&:location_name)
    taken = in_other_accounts(reachable.keys).pluck(:location_name)
    reachable.values.sort_by { |profile| profile[:title].downcase }.map do |profile|
      record = here[profile[:location_name]]
      profile.merge(connected: record.present? && record.working?, known: record.present?, taken: taken.include?(profile[:location_name]))
    end
  end

  # The location names of every profile the login reaches.
  def reached
    reachable.keys
  end

  # Uses these profiles too. The ones that are there stay.
  def add(location_names)
    # Always in the same order, so that two accounts saving at once do not wait for each other.
    names = location_names.uniq.sort
    refuse_unknown(names - reachable.keys)

    write do
      refuse_taken(names)
      renew
      names.each { |name| bring(reachable.fetch(name)) }
    end
  rescue ActiveRecord::RecordNotUnique, ActiveRecord::Deadlocked
    # Another account took one of them a moment ago.
    refuse_taken(names)
    raise GoogleBusiness::Error, :busy
  end

  # After a new login: the chosen profiles it does not reach stop being used, and the page of
  # each one asks what to do with it.
  def check
    write { renew }
  end

  # Which Google account the login is, for the ones that do not know it yet.
  def identify
    owner = client.owner
    with_login { @connection.update!(owner) } if owner.present?
  end

  private

  attr_reader :client

  def write
    # Everything Google has to say, before the lock.
    reachable
    owner = client.owner
    with_login do
      yield
      @connection.update!(profiles_checked_at: Time.current, **owner)
    end
  end

  def with_login
    @connection.with_lock do
      # Somebody changed the login while Google was answering.
      raise GoogleBusiness::Error, :token_required if @connection.refresh_token != @token

      yield
    end
  rescue ActiveRecord::RecordNotFound
    # Or removed it.
    raise GoogleBusiness::Error, :token_required
  end

  # What Google says now of the profiles of this login.
  def renew
    @connection.profiles.order(:location_name).each do |record|
      seen = reachable[record.location_name]
      seen ? use(record, seen) : record.update!(lost_at: record.lost_at || Time.current)
    end
  end

  # Another login of the account may have it. It stays there while that one works.
  def bring(profile)
    record = GoogleBusinessProfile.find_or_initialize_by(account_id: @connection.account_id, location_name: profile[:location_name])
    before = record.google_business_connection
    return if record.persisted? && record.working?

    use(record, profile)
    before.leave! if before && before != @connection
  end

  # Another login may see the same profile in another group of Google.
  def use(record, profile)
    record.update!(google_business_connection: @connection, lost_at: nil, **profile.slice(:google_account_name, :title, :address))
  end

  def in_other_accounts(names)
    GoogleBusinessProfile.where(location_name: names).where.not(account_id: @connection.account_id)
  end

  def refuse_unknown(names)
    raise GoogleBusiness::Error, :profile_unknown if names.any?
  end

  def refuse_taken(names)
    titles = in_other_accounts(names).pluck(:title)
    raise GoogleBusiness::Error.new(:profile_taken, titles: titles.join(', ')) if titles.any?
  end

  # location_name => profile. Google lists a profile again in each group that has it.
  def reachable
    @reachable ||= read_locations.each_with_object({}) do |(account_name, location), found|
      found[location['name']] ||= profile(account_name, location) if location['name'].present?
    end
  end

  # One group that Google refuses does not hide the profiles of the others.
  def read_locations
    refusal = nil
    found = client.accounts.pluck('name').compact.flat_map do |account_name|
      client.locations(account_name).map { |location| [account_name, location] }
    rescue GoogleBusiness::Error => e
      raise unless e.reason == :access_denied

      refusal = e
      []
    end
    raise refusal if refusal && found.empty?

    found
  end

  def profile(account_name, location)
    {
      google_account_name: account_name,
      location_name: location['name'],
      title: (location['title'].presence || location['name']).truncate(255),
      address: self.class.address(location['storefrontAddress']),
      verified: location.dig('metadata', 'hasVoiceOfMerchant') == true
    }
  end
end
