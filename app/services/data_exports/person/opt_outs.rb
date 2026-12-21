# Why the person does not get messages: asked to stop, stopped marketing on WhatsApp or is in the blacklist.
class DataExports::Person::OptOuts
  def initialize(contact, include_internal:)
    @contact = contact
    @include_internal = include_internal
  end

  def rows
    asked + marketing + blacklist
  end

  private

  def asked
    owned(CrmContactOptOut).map { |record| { created_at: record.created_at, reason: record.reason, keyword: record.keyword } }
  end

  def marketing
    owned(WhatsappMarketingPreference.opted_out).map { |record| { created_at: record.changed_at, reason: 'whatsapp_marketing', keyword: nil } }
  end

  # What the team wrote about the person is internal.
  def blacklist
    owned(ContactBlacklistEntry).map do |record|
      { created_at: record.created_at, reason: 'blacklist', keyword: nil, description: (record.reason if @include_internal) }.compact
    end
  end

  def owned(model)
    model.where(account_id: @contact.account_id, contact_id: @contact.id).order(:id)
  end
end
