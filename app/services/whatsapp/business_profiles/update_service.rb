# Saves the changed fields of a WhatsApp business profile at Meta and reads the profile again.
#
# Only the fields received are sent: a field left out stays as it is at Meta, an empty one is cleared.
# The picture and the texts do not depend on each other, and the answer tells what was saved and what was not.
class Whatsapp::BusinessProfiles::UpdateService
  FIELDS = %w[about address description email websites vertical].freeze
  # Only the address limit is in Meta's documentation. Meta says the others when it refuses a text.
  ADDRESS_LIMIT = 256
  VERTICALS = %w[OTHER AUTO BEAUTY APPAREL EDU ENTERTAIN EVENT_PLAN FINANCE GROCERY GOVT HOTEL HEALTH NONPROFIT PROF_SERVICES RETAIL
                 TRAVEL RESTAURANT ALCOHOL ONLINE_GAMBLING PHYSICAL_GAMBLING OTC_DRUGS].freeze
  PICTURE_TYPES = %w[image/jpeg image/png].freeze
  # Our own limit: Meta's documentation gives none.
  PICTURE_MAX_MEGABYTES = 5

  def initialize(channel, fields, picture: nil)
    @channel = channel
    @fields = normalize(fields)
    @picture = picture
    @saved = []
    @failed = []
  end

  def perform
    save_fields(@fields.reject { |field, value| invalid?(field, value) })
    save_picture if @picture

    profile = Whatsapp::BusinessProfileService.new(@channel, api_version: Whatsapp::HealthService.api_version).fetch
    flag_fields_not_cleared(profile) if profile
    { saved: @saved, failed: @failed, business_profile: profile }
  end

  private

  def normalize(fields)
    fields.to_h.stringify_keys.slice(*FIELDS).to_h do |field, value|
      [field, field == 'websites' ? Array(value).map { |site| site.to_s.strip }.compact_blank : value.to_s.strip]
    end
  end

  def invalid?(field, value)
    if field == 'address' && value.length > ADDRESS_LIMIT
      fail_field(field, text('address_too_long', count: ADDRESS_LIMIT))
    elsif field == 'vertical' && VERTICALS.exclude?(value)
      fail_field(field, text('invalid_vertical'))
    end
  end

  # Meta refuses the whole request because of one bad value, so then each field goes on its own:
  # the good ones are saved and the bad one gets its reason.
  def save_fields(fields)
    return if fields.empty?

    api_client.update_profile(fields)
    @saved.concat(fields.keys)
  rescue Whatsapp::BusinessProfiles::ApiClient::Error => e
    return fields.each { |field, value| save_fields({ field => value }) } if e.kind == :parameter && fields.many?

    fields.each_key { |field| fail_field(field, e.message) }
  end

  def save_picture
    error = picture_error
    return fail_field('picture', error) if error

    handle = api_client.upload_picture(@picture.read, picture_type)
    api_client.update_profile('profile_picture_handle' => handle)
    @saved << 'picture'
  rescue Whatsapp::BusinessProfiles::ApiClient::Error => e
    fail_field('picture', e.message)
  end

  def picture_error
    return text('picture_type') unless @picture.respond_to?(:read) && PICTURE_TYPES.include?(picture_type)

    text('picture_size', count: PICTURE_MAX_MEGABYTES) if @picture.size > PICTURE_MAX_MEGABYTES.megabytes
  end

  # The real type, from the content: the file name and the type sent by the browser are not trusted.
  def picture_type
    @picture_type ||= Marcel::MimeType.for(@picture).tap { @picture.rewind }
  end

  def flag_fields_not_cleared(profile)
    (@saved & @fields.select { |_, value| value.empty? }.keys).each do |field|
      next if Array(profile[field]).compact_blank.empty?

      @saved.delete(field)
      fail_field(field, text('not_cleared'))
    end
  end

  def fail_field(field, message)
    @failed << { field: field, message: message }
  end

  def text(key, **)
    I18n.t("whatsapp_business_profile.errors.#{key}", **)
  end

  def api_client
    @api_client ||= Whatsapp::BusinessProfiles::ApiClient.new(@channel)
  end
end
