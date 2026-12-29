# The Google Business profiles a login reaches and which ones the account uses.
class GoogleBusiness::ProfileSelection
  def initialize(connection)
    @connection = connection
    @token = connection.refresh_token
  end

  # Every profile the login reaches, by title. `taken` ones are in use in another
  # account of this installation. An empty list: the Google login has no profile.
  def available
    chosen = @connection.profiles.pluck(:location_name)
    taken = in_other_accounts(reachable.keys).pluck(:location_name)
    reachable.values.map { |profile| profile.merge(chosen: chosen.include?(profile[:location_name]), taken: taken.include?(profile[:location_name])) }
             .sort_by { |profile| profile[:title].downcase }
  end

  # Uses these profiles and leaves the others. An empty list leaves all of them.
  def save(location_names)
    names = location_names.uniq
    refuse_unknown(names - reachable.keys) if names.any?

    @connection.with_lock do
      # Somebody disconnected or changed the login while Google was answering.
      raise GoogleBusiness::Error, :token_required if @connection.refresh_token != @token

      refuse_taken(in_other_accounts(names).pluck(:title))
      @connection.profiles.where.not(location_name: names).delete_all
      names.each { |name| use(reachable.fetch(name)) }
    end
  rescue ActiveRecord::RecordNotUnique
    # Another account took it a moment ago.
    refuse_taken(names.map { |name| reachable.fetch(name)[:title] })
  end

  private

  def use(profile)
    record = @connection.profiles.find_or_initialize_by(location_name: profile[:location_name])
    record.update!(account_id: @connection.account_id, **profile.slice(:google_account_name, :title, :address))
  end

  def in_other_accounts(names)
    GoogleBusinessProfile.where(location_name: names).where.not(account_id: @connection.account_id)
  end

  def refuse_unknown(names)
    raise GoogleBusiness::Error, :profile_unknown if names.any?
  end

  def refuse_taken(titles)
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
      address: address(location['storefrontAddress']),
      verified: location.dig('metadata', 'hasVoiceOfMerchant') == true
    }
  end

  # Businesses that go to the customer have no address.
  def address(parts)
    return if parts.blank?

    [*parts['addressLines'], parts['locality'], parts['administrativeArea']].compact_blank.join(', ').truncate(255).presence
  end

  def client
    @client ||= GoogleBusiness::Client.new(@token)
  end
end
