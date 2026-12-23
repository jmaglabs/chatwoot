# Finds the contact of an imported conversation by phone (E.164, with and without the Brazilian ninth
# digit) and reuses it. A missing contact is inserted without model callbacks, so no "contact created"
# webhook or automation runs for history.
class InboxHistoryImport::ContactResolver
  Result = Struct.new(:contact, :contact_inbox, :created, keyword_init: true)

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

  private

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
