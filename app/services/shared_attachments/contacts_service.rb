# Sends existing contacts of the account. Only ids come in: the data of each card
# is read from the record. One message per contact, as WhatsApp delivers them to
# us, so each one has its own bubble, status and retry.
class SharedAttachments::ContactsService < SharedAttachments::BaseService
  MAX_CONTACTS = 10

  def perform
    ensure_sendable!(SharedAttachments::CONTACT)
    raise_error('contacts_required') if contact_ids.empty?
    raise_error('too_many_contacts', max: MAX_CONTACTS) if contact_ids.size > MAX_CONTACTS
    raise_error('contact_not_found') if contacts.size != contact_ids.size

    without_phone = contacts.find { |contact| contact.phone_number.blank? }
    raise_error('contact_without_phone', name: without_phone.name) if without_phone

    ActiveRecord::Base.transaction { contacts.map { |contact| create_message!(card_for(contact)) } }
  end

  private

  def contact_ids
    @contact_ids ||= Array(@params[:contact_ids]).map(&:to_i).uniq
  end

  # In the order they were chosen.
  def contacts
    @contacts ||= @conversation.account.contacts.where(id: contact_ids).index_by(&:id).values_at(*contact_ids).compact
  end

  def card_for(contact)
    SharedAttachments::ContactCard.new(contact, email: include?('email'), company: include?('company')).attachment
  end

  def include?(extra)
    contact_extras.include?(extra) && ActiveModel::Type::Boolean.new.cast(@params["include_#{extra}"]) == true
  end
end
