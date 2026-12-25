# Finds the contact of an imported conversation by phone (E.164, with and without the Brazilian ninth
# digit) and reuses it. A missing contact is inserted without model callbacks, so no "contact created"
# webhook or automation runs for history.
class InboxHistoryImport::ContactResolver
  Result = Struct.new(:contact, :contact_inbox, :created, keyword_init: true)
  # Name of a contact without phone whose source has no name either.
  NO_PHONE_NAME = 'Sem telefone válido (origem %<key>s)'.freeze
  NO_PHONE_KEY_SQL = "additional_attributes -> 'import' ->> 'contato_sem_telefone'".freeze

  def initialize(account:, inbox:, batch:, dry_run: false)
    @account = account
    @inbox = inbox
    @batch = batch
    @dry_run = dry_run
    @planned = Set.new
  end

  def self.e164(phone)
    digits = phone.to_s.gsub(/\D/, '')
    return if digits.blank?

    # Brazilian numbers sometimes come without the country code: DDD + 8 or 9 digits.
    digits = "55#{digits}" if digits.length.between?(10, 11) && !phone.to_s.strip.start_with?('+')
    "+#{digits}" if digits.length.between?(8, 15)
  end

  # The same customer with and without the Brazilian ninth digit.
  def self.lookup_key(phone)
    phone.sub(/\A\+55(\d{2})9(\d{8})\z/, '+55\\1\\2')
  end

  def resolve(data)
    phone = self.class.e164(data[:phone])
    raise ArgumentError, 'contato sem telefone válido' if phone.nil?

    contact = Contacts::PhoneLookupService.new(account: @account, phone_number: phone).perform
    created = contact.nil?
    # A dry run creates nothing, so the next conversation of the same customer would not find the
    # contact: count it once, as the real run does.
    return Result.new(contact: contact, contact_inbox: nil, created: created && @planned.add?(self.class.lookup_key(phone)).present?) if @dry_run

    contact ||= insert_contact(data, phone)
    Result.new(contact: contact, contact_inbox: contact_inbox_for(contact), created: created)
  end

  # A contact the source has without a valid phone: found again by its id in the source (or by the conversation
  # when the source has no contact id), never by phone, and no phone is made up. The original identifier stays in
  # additional_attributes['import']['telefone_original'] for the team to find the person.
  def resolve_without_phone(data, conversation_external_id)
    key = data[:external_id].presence || "conversa-#{conversation_external_id}"
    contact = @account.contacts.where("#{NO_PHONE_KEY_SQL} = ?", key).order(:id).first
    created = contact.nil?
    return Result.new(contact: contact, contact_inbox: nil, created: created && @planned.add?("sem-telefone:#{key}").present?) if @dry_run

    contact ||= insert_contact_without_phone(data, key)
    Result.new(contact: contact, contact_inbox: contact_inbox_without_phone(contact, key), created: created)
  end

  private

  def insert_contact_without_phone(data, key)
    now = Time.current
    import = import_marker(data[:external_id]).merge('contato_sem_telefone' => key, 'telefone_invalido' => true,
                                                     'telefone_original' => data[:phone]).compact
    id = Contact.insert_all!( # rubocop:disable Rails/SkipsModelValidations -- no callbacks: no contact_created webhook for history
      [{ account_id: @account.id, name: data[:name].presence || format(NO_PHONE_NAME, key: key), contact_type: Contact.contact_types[:lead],
         additional_attributes: { 'import' => import }, created_at: now, updated_at: now }],
      returning: [:id]
    ).first['id']
    Contact.find(id)
  end

  # The conversation needs a contact inbox. Its source id is not a phone (the channel refuses it), so it can never be
  # taken for a WhatsApp number: nothing could be sent to it even outside the blacklist.
  def contact_inbox_without_phone(contact, key)
    ContactInbox.find_by(contact_id: contact.id, inbox_id: @inbox.id) ||
      ContactInbox.new(contact: contact, inbox: @inbox, source_id: "sem-telefone:#{key}").tap { |record| record.save!(validate: false) }
  end

  def insert_contact(data, phone)
    now = Time.current
    id = Contact.insert_all!( # rubocop:disable Rails/SkipsModelValidations -- no callbacks: no contact_created webhook for history
      [{ account_id: @account.id, name: data[:name].presence || phone, phone_number: phone, contact_type: Contact.contact_types[:lead],
         additional_attributes: { 'import' => import_marker(data[:external_id]) }, created_at: now, updated_at: now }],
      returning: [:id]
    ).first['id']
    Contact.find(id)
  end

  def contact_inbox_for(contact)
    ContactInbox.find_by(contact_id: contact.id, inbox_id: @inbox.id) ||
      ContactInbox.create!(contact: contact, inbox: @inbox, source_id: contact.phone_number.delete_prefix('+'))
  end

  def import_marker(external_id)
    { 'source' => InboxHistoryImport::SOURCE, 'external_id' => external_id, 'batch' => @batch }.compact
  end
end
