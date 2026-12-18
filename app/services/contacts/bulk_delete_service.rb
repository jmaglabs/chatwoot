class Contacts::BulkDeleteService
  def initialize(account:, contact_ids: [])
    @account = account
    @contact_ids = Array(contact_ids).compact
  end

  # One contact that cannot be deleted does not stop the others.
  def perform
    return if @contact_ids.blank?

    contacts.find_each do |contact|
      Contacts::DestroyService.new(contact).perform
    rescue Contacts::DestroyService::ContactOnline, ActiveRecord::ActiveRecordError => e
      Rails.logger.warn("Contact #{contact.id} not deleted in bulk: #{e.class}")
    end
  end

  private

  def contacts
    @account.contacts.where(id: @contact_ids)
  end
end
