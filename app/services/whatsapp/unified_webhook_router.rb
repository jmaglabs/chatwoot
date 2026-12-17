# Splits a WhatsApp Cloud webhook that arrived on the single callback URL (/webhooks/whatsapp)
# into one payload per change and finds the inbox of each one from value.metadata
# (phone_number_id, with display_phone_number as support). One POST from Meta can carry
# changes of several numbers, and so of several accounts (JMAG Labs fork).
class Whatsapp::UnifiedWebhookRouter
  Part = Struct.new(:channel, :field, :payload, keyword_init: true)

  # Meta's conversion tracking events; the per-number route acknowledges them without a job too.
  SKIPPED_FIELDS = %w[tracking_events].freeze

  def initialize(payload)
    @payload = payload
  end

  def parts
    Array(@payload[:entry]).flat_map do |entry|
      next [] unless entry.is_a?(Hash)

      Array(entry[:changes]).filter_map { |change| build_part(entry, change) }
    end
  end

  private

  def build_part(entry, change)
    return unless change.is_a?(Hash)
    return if SKIPPED_FIELDS.include?(change[:field])

    Part.new(channel: channel_for(change), field: change[:field], payload: part_payload(entry, change))
  end

  # Same shape as Meta's payload, with only this change, so Webhooks::WhatsappEventsJob reads it as before.
  def part_payload(entry, change)
    {
      object: @payload[:object],
      entry: [entry.except(:changes).merge(changes: [change])]
    }.with_indifferent_access
  end

  def channel_for(change)
    metadata = change.dig(:value, :metadata)
    return unless metadata.is_a?(Hash)
    return if metadata[:phone_number_id].blank?

    @channels ||= {}
    key = [metadata[:phone_number_id].to_s, metadata[:display_phone_number].to_s]
    return @channels[key] if @channels.key?(key)

    @channels[key] = Whatsapp::WebhookChannelFinderService.new(
      display_phone_number: metadata[:display_phone_number],
      phone_number_id: metadata[:phone_number_id].to_s
    ).perform
  end
end
