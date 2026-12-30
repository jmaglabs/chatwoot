# Finds the contact of a lead (by e-mail, then phone) or creates it. Must run
# inside a transaction: each identity is locked until the transaction ends, so
# two posts for the same person never create two contacts (the phone has no
# unique index).
#
# fields[:custom_attributes] holds the custom fields of the source form; like
# the name, they only fill what the contact does not have yet.
#
# Nobody proves what is typed in a form: the contact remembers when it joined an
# e-mail and a phone (Crm::Ai::PersonProof).
class Crm::LeadSources::ContactResolver
  def initialize(account, fields)
    @account = account
    @fields = fields
  end

  def perform
    lock_identities
    contact = find_contact
    return fill_blanks(contact) if contact

    create_contact
  rescue ActiveRecord::RecordNotUnique
    find_contact || raise
  end

  private

  def lock_identities
    keys = [@fields[:email], @fields[:phone]].compact.map { |identity| "crm_lead:#{@account.id}:#{identity}" }.sort
    keys.each do |key|
      ActiveRecord::Base.connection.select_value(
        ActiveRecord::Base.sanitize_sql_array(['SELECT 1 FROM pg_advisory_xact_lock(hashtext(?))', key])
      )
    end
  end

  def find_contact
    scope = Contact.where(account_id: @account.id)
    by_email = scope.where('lower(email) = ?', @fields[:email]).order(:id).first if @fields[:email].present?
    by_email || (@fields[:phone].present? ? scope.where(phone_number: @fields[:phone]).order(:id).first : nil)
  end

  # A savepoint, so a unique violation does not abort the outer transaction.
  def create_contact
    ActiveRecord::Base.transaction(requires_new: true) do
      contact = Contact.new(
        account: @account, name: contact_name, email: @fields[:email], phone_number: @fields[:phone], contact_type: :lead,
        custom_attributes: @fields[:custom_attributes] || {}
      )
      Crm::Ai::PersonProof.typed_address(contact) if contact.email.present? && contact.phone_number.present?
      contact.save!
      contact
    end
  end

  # Fills what the contact does not have yet; never overwrites.
  def fill_blanks(contact)
    contact.name = @fields[:name] if contact.name.blank? && @fields[:name].present?
    fill_identity(contact, :email, @fields[:email])
    fill_identity(contact, :phone_number, @fields[:phone])
    fill_custom_attributes(contact)
    contact.contact_type = :lead if contact.visitor?
    contact.save! if contact.changed?
    contact
  end

  def fill_custom_attributes(contact)
    current = contact.custom_attributes || {}
    added = (@fields[:custom_attributes] || {}).select { |key, _| current[key].nil? || current[key] == '' }
    contact.custom_attributes = current.merge(added) if added.any?
  end

  def fill_identity(contact, attribute, value)
    return if value.blank? || contact.public_send(attribute).present?
    return if Contact.where(account_id: @account.id).where(attribute => value).where.not(id: contact.id).exists?

    contact.public_send("#{attribute}=", value)
    Crm::Ai::PersonProof.typed_address(contact)
  end

  def contact_name
    @fields[:name].presence || @fields[:email].to_s.split('@').first.presence || @fields[:phone]
  end
end
