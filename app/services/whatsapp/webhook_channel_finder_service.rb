# Resolves the WhatsApp channel for an inbound WhatsApp Cloud webhook. Meta's
# display_phone_number can arrive formatted or in a country-specific variant (e.g. Brazil
# omits the mobile 9, Argentina adds a digit after the country code), so we try the
# raw digits first and then a normalized fallback, accepting only a candidate whose
# phone_number_id matches. Without a match, a phone_number_id held by a single inbox is used.
class Whatsapp::WebhookChannelFinderService
  def initialize(display_phone_number:, phone_number_id:)
    @display_phone_number = display_phone_number
    @phone_number_id = phone_number_id
  end

  def perform
    channel_by_display_number || channel_by_phone_number_id
  end

  private

  def channel_by_display_number
    return if digits.blank?

    candidates = [
      Channel::Whatsapp.find_by(phone_number: "+#{digits}"),
      channel_by_normalized_number
    ]
    candidates.compact.find { |channel| channel.provider_config['phone_number_id'] == @phone_number_id.to_s }
  end

  # Fallback when the display number is missing or stored in another format (JMAG Labs fork):
  # Meta's phone_number_id names one number, so it is used only when exactly one inbox has it.
  def channel_by_phone_number_id
    return if @phone_number_id.blank?

    matches = Channel::Whatsapp.where("provider_config->>'phone_number_id' = ?", @phone_number_id.to_s).limit(2).to_a
    matches.first if matches.one?
  end

  def digits
    @digits ||= @display_phone_number.to_s.gsub(/[^0-9]/, '')
  end

  def channel_by_normalized_number
    normalizer = Whatsapp::PhoneNumberNormalizationService::NORMALIZERS
                 .lazy.map(&:new).find { |n| n.handles_country?(digits) }
    return unless normalizer

    Channel::Whatsapp.find_by(phone_number: "+#{normalizer.normalize(digits)}")
  end
end
