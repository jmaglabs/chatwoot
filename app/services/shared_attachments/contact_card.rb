# The card of a contact, kept in the attachment: a retry sends the same data the
# agent checked, even when the record changed in between. Same keys as a received
# contact (fallback_title is the phone; firstName and lastName in meta).
class SharedAttachments::ContactCard
  def initialize(contact, email: false, company: false)
    @contact = contact
    @email = email
    @company = company
  end

  def attachment
    { file_type: :contact, fallback_title: @contact.phone_number, meta: meta }
  end

  private

  def meta
    first_name, last_name = full_name.split(' ', 2)
    {
      firstName: first_name, lastName: last_name, contactId: @contact.id, waId: wa_id,
      email: (@contact.email if @email), company: (@contact.additional_attributes&.dig('company_name') if @company)
    }.compact_blank
  end

  def full_name
    @contact.name.to_s.squish.presence || @contact.phone_number
  end

  # Only a number that already wrote to us on WhatsApp is known to have WhatsApp:
  # an inbox link alone is also created for numbers we never confirmed.
  def wa_id
    numbers = Whatsapp::PhoneNumberNormalizationService.new(nil).phone_number_candidates(@contact.phone_number.delete('^0-9'))
    links = @contact.contact_inboxes.joins(:inbox).where(inboxes: { channel_type: 'Channel::Whatsapp' }, source_id: numbers)
    Message.incoming.joins(:conversation).where(conversations: { contact_inbox_id: links.select(:id) })
           .reorder(id: :desc).joins(conversation: :contact_inbox).pick('contact_inboxes.source_id')
  end
end
