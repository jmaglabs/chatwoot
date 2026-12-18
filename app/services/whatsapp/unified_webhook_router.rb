# Splits a WhatsApp Cloud webhook that arrived on the single callback URL (/webhooks/whatsapp)
# into one payload per change and finds the inbox of each one from value.metadata
# (phone_number_id, with display_phone_number as support). One POST from Meta can carry
# changes of several numbers, and so of several accounts (JMAG Labs fork).
#
# Templates, account and limit events have no metadata, only entry.id (the WhatsApp account), so they
# go to every inbox of that WhatsApp account, one part each (Whatsapp::AccountEvents::Processor::FIELDS).
# When the event names a number, only the inbox of that number gets it.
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

      Array(entry[:changes]).flat_map { |change| build_parts(entry, change) }
    end
  end

  private

  def build_parts(entry, change)
    return [] unless change.is_a?(Hash)
    return [] if SKIPPED_FIELDS.include?(change[:field])

    channels = account_field?(change) ? business_account_channels(entry, change) : [channel_for(change)]
    channels = [nil] if channels.empty? # still a part, so the controller logs it as unknown
    channels.map { |channel| Part.new(channel: channel, field: change[:field], payload: part_payload(entry, change)) }
  end

  def account_field?(change)
    Whatsapp::AccountEvents::Processor::FIELDS.include?(change[:field])
  end

  def business_account_channels(entry, change)
    channels = Channel::Whatsapp.for_business_account(Whatsapp::AccountEvents::Processor.business_account_id(entry, change)).to_a
    value = change[:value].is_a?(Hash) ? change[:value] : {}
    if value[:entity_type] == 'PHONE_NUMBER'
      return channels.select { |channel| channel.provider_config['phone_number_id'].to_s == value[:entity_id].to_s }
    end

    number = (value[:display_phone_number] || value[:phone_number]).to_s.gsub(/\D/, '')
    number.present? ? channels.select { |channel| same_number?(channel, number) } : channels
  end

  def same_number?(channel, number)
    Whatsapp::PhoneNumberNormalizationService.new(nil).phone_number_candidates(number).include?(channel.phone_number.delete_prefix('+'))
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
