# Finds or creates the contact inbox of a chat of a QR provider inbox. The source id is the phone
# digits, as in every WhatsApp inbox, or "<digits>@lid" while WhatsApp hides the phone.
class Whatsapp::Qr::ContactResolver
  def initialize(channel:, chat:, push_name: nil)
    @inbox = channel.inbox
    @chat = chat.to_s
    @push_name = push_name
  end

  def perform
    contact_inbox = existing_contact_inbox || ContactInboxWithContactBuilder.new(
      inbox: @inbox, source_id: @chat, contact_attributes: contact_attributes
    ).perform
    update_contact_name(contact_inbox.contact)
    contact_inbox
  end

  private

  def lid?
    @chat.include?('@')
  end

  def existing_contact_inbox
    source_ids = ([@chat] + phone_candidates).uniq
    @inbox.contact_inboxes.where(source_id: source_ids).min_by { |contact_inbox| source_ids.index(contact_inbox.source_id) }
  end

  def phone_candidates
    return [] if lid?

    @phone_candidates ||= Whatsapp::PhoneNumberNormalizationService.new(@inbox).phone_number_candidates(@chat)
  end

  def contact_attributes
    numbers = phone_candidates.map { |number| "+#{number}" }
    { name: @push_name || numbers.first || @chat.split('@').first, phone_number: numbers.first, phone_number_candidates: numbers.drop(1) }
  end

  # Keeps the push name and replaces placeholder names (the phone or the lid) once it is known.
  def update_contact_name(contact)
    return if @push_name.blank?

    # The push name is kept apart on every message; the contact's own name only replaces a placeholder.
    contact.remember_whatsapp_name!(@push_name)
    return if contact.name == @push_name
    return unless contact.name.blank? || contact.name == contact.phone_number || contact.name == @chat.split('@').first

    contact.update!(name: @push_name)
  end
end
