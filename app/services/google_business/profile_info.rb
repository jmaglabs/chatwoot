# The data of a profile as the page "Perfil" shows it, from what Google has now.
class GoogleBusiness::ProfileInfo
  OPEN = 'open'.freeze
  STATUSES = [OPEN, 'closed_temporarily', 'closed_permanently'].freeze

  # location: GoogleBusiness::Client#location. today: on the clock of the business.
  pattr_initialize :location, [:today!]

  def payload
    editable.merge(
      version: version, hours_editable: simple_hours?,
      # Without this, Google takes no change.
      verified: metadata['hasVoiceOfMerchant'] == true,
      # Something is waiting for Google, or Google changed something by itself.
      pending: metadata['hasPendingEdits'] == true, changed_by_google: metadata['hasGoogleUpdated'] == true,
      address: GoogleBusiness::ProfileSelection.address(location['storefrontAddress']),
      category: location.dig('categories', 'primaryCategory', 'displayName'),
      maps_url: web(metadata['mapsUri']), review_url: web(metadata['newReviewUri'])
    )
  end

  # What the person is looking at: a change made meanwhile on Google is not written over (GoogleBusiness::ProfileChanges).
  def version
    @version ||= Digest::SHA256.hexdigest([editable, periods].to_json)
  end

  def hours?
    periods.any?
  end

  def simple_hours?
    GoogleBusiness::Hours.simple?(periods)
  end

  def special_hours?
    special_rows.any?
  end

  private

  def editable
    @editable ||= {
      title: location['title'].to_s, phones: location['phoneNumbers'].to_h.values_at('primaryPhone', 'additionalPhones').flatten.compact_blank,
      website: location['websiteUri'].to_s, description: location.dig('profile', 'description').to_s,
      status: location.dig('openInfo', 'status').to_s.downcase.presence_in(STATUSES) || OPEN,
      hours: GoogleBusiness::Hours.rows(periods), special_hours: special_rows
    }
  end

  def periods
    Array(location.dig('regularHours', 'periods')).grep(Hash)
  end

  # The days that went by stay in Google for nothing.
  def special_rows
    @special_rows ||= GoogleBusiness::Hours.special_rows(Array(location.dig('specialHours', 'specialHourPeriods')).grep(Hash))
                                           .select { |row| row[:date] >= today.iso8601 }.sort_by { |row| [row[:date], row[:opens].to_s] }
  end

  def metadata
    location['metadata'].to_h
  end

  def web(address)
    address if Social::PublicationRules.web_address?(address)
  end
end
