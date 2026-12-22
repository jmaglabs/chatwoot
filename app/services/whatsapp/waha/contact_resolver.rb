# Finds or creates the contact inbox of a WAHA chat. Chats come as "<phone>@c.us" or, more and
# more, as "<lid>@lid", which hides the phone; WAHA can map a lid back to the phone when it knows it.
# The source id is the phone digits, as in every WhatsApp inbox (so conversations started from the
# dashboard reach the same contact), or the lid while the phone is unknown.
class Whatsapp::Waha::ContactResolver
  def initialize(channel:, chat_id:, push_name: nil)
    @channel = channel
    @inbox = channel.inbox
    @chat_id = chat_id
    @push_name = push_name
  end

  def perform
    contact_inbox = existing_contact_inbox || ContactInboxWithContactBuilder.new(
      inbox: @inbox, source_id: source_id, contact_attributes: contact_attributes
    ).perform
    update_contact_name(contact_inbox.contact)
    contact_inbox
  end

  private

  # A contact first seen by phone (@c.us) may later write from a lid, and the other way round.
  def existing_contact_inbox
    source_ids = ([source_id] + phone_candidates + [@chat_id]).uniq
    @inbox.contact_inboxes.where(source_id: source_ids).min_by { |contact_inbox| source_ids.index(contact_inbox.source_id) }
  end

  def source_id
    phone_digits || @chat_id
  end

  def contact_attributes
    numbers = phone_candidates.map { |number| "+#{number}" }
    {
      name: @push_name || numbers.first || @chat_id.split('@').first,
      phone_number: numbers.first,
      phone_number_candidates: numbers.drop(1)
    }
  end

  def phone_candidates
    return [] if phone_digits.blank?

    @phone_candidates ||= Whatsapp::PhoneNumberNormalizationService.new(@inbox).phone_number_candidates(phone_digits)
  end

  def phone_digits
    return @phone_digits if defined?(@phone_digits)

    @phone_digits = Whatsapp::Waha::ChatId.phone(@chat_id) || lid_phone
  end

  def lid_phone
    return unless Whatsapp::Waha::ChatId.lid?(@chat_id)

    response = Whatsapp::Waha::Client.new.phone_number_for_lid(@channel.provider_config['session'], @chat_id)
    Whatsapp::Waha::ChatId.phone(response['pn']) if response.is_a?(Hash)
  rescue Whatsapp::Waha::Client::Error => e
    Rails.logger.warn "[WAHA] Could not resolve lid for channel #{@channel.id}: #{e.message}"
    nil
  end

  # Keeps the push name and replaces placeholder names (the phone or the lid) once it is known.
  def update_contact_name(contact)
    return if @push_name.blank?

    # The push name is kept apart on every message; the contact's own name only replaces a placeholder.
    contact.remember_whatsapp_name!(@push_name)
    return if contact.name == @push_name
    return unless contact.name.blank? || contact.name == contact.phone_number || contact.name == @chat_id.split('@').first

    contact.update!(name: @push_name)
  end
end
