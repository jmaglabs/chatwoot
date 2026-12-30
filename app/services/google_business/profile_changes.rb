# What a person changed in the page "Perfil", in the fields of Google. Only these fields go, so the others stay as they are there.
class GoogleBusiness::ProfileChanges
  # The name of each one here and in the activity log => the field of Google.
  FIELDS = {
    'title' => 'title', 'phones' => 'phoneNumbers', 'website' => 'websiteUri', 'description' => 'profile.description',
    'status' => 'openInfo.status', 'hours' => 'regularHours', 'special_hours' => 'specialHours'
  }.freeze
  # Closing for good is only on Google.
  STATUSES = %w[open closed_temporarily].freeze
  DESCRIPTION = 750
  PHONE = /\A[+(\d][\d\s().-]{6,28}\d\z/

  # values: only what changed. now: the GoogleBusiness::ProfileInfo of this moment.
  def initialize(values, now:, today:)
    @values = values.to_h.with_indifferent_access.slice(*FIELDS.keys)
    @now = now
    @today = today
  end

  def fields
    @values.keys
  end

  def mask
    FIELDS.values_at(*fields)
  end

  # A Location with the changes. What the person emptied is in the mask only.
  def location
    refuse(:special_without_hours) if special_alone?

    fields.each_with_object({}) do |field, location|
      value = send(field)
      next if value.blank?

      location.deep_merge!(FIELDS[field].split('.').reverse.inject(value) { |inner, name| { name => inner } })
    end
  end

  private

  def title
    text('title').presence || refuse(:name_blank)
  end

  def phones
    numbers = Array(@values['phones']).map { |number| number.to_s.strip }.compact_blank
    refuse(:phone_invalid) unless numbers.all?(PHONE)
    { primaryPhone: numbers.first, additionalPhones: numbers.drop(1) } if numbers.any?
  end

  def website
    address = text('website')
    refuse(:website_invalid) unless address.blank? || Social::PublicationRules.web_address?(address)
    address
  end

  def description
    text('description').tap { |description| refuse(:description_long) if description.length > DESCRIPTION }
  end

  def status
    @values['status'].presence_in(STATUSES)&.upcase || refuse(:profile_refused)
  end

  def hours
    refuse(:hours_on_google) unless @now.simple_hours?

    periods = GoogleBusiness::Hours.periods(rows('hours'))
    { periods: periods } if periods.any?
  end

  def special_hours
    periods = GoogleBusiness::Hours.special_periods(rows('special_hours'), today: @today)
    { specialHourPeriods: periods } if periods.any?
  end

  # Google takes no special day without the hours of the week.
  def special_alone?
    special = @values.key?('special_hours') ? rows('special_hours').any? : @now.special_hours?
    regular = @values.key?('hours') ? rows('hours').any? : @now.hours?
    special && !regular && fields.intersect?(%w[hours special_hours])
  end

  def rows(field)
    Array(@values[field]).map(&:symbolize_keys)
  end

  def text(field)
    @values[field].to_s.delete("\0").strip
  end

  def refuse(reason)
    raise GoogleBusiness::Error, reason
  end
end
