# Does the action on one item and says why when it could not.
class BulkOperations::ItemAction
  ACTIONS = {
    'Contact' => %w[add_labels remove_labels block unblock delete],
    'Company' => %w[delete]
  }.freeze

  def initialize(operation)
    @operation = operation
  end

  # Returns nil when it worked, or the reason: not_found, online, invalid, error.
  def perform(item)
    return 'not_found' if item.nil?

    item.is_a?(Company) ? Companies::DeleteJob.perform_now(company_id: item.id) : perform_on_contact(item)
    nil
  rescue Contacts::DestroyService::ContactOnline
    'online'
  rescue ActiveRecord::RecordInvalid
    'invalid'
  rescue ActiveRecord::RecordNotFound
    'not_found'
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: item&.account).capture_exception
    'error'
  end

  private

  def perform_on_contact(contact)
    case @operation.action
    when 'delete' then Contacts::DestroyService.new(contact).perform
    when 'block' then contact.update!(blocked: true)
    when 'unblock' then contact.update!(blocked: false)
    when 'add_labels' then contact.add_labels(@operation.labels)
    when 'remove_labels' then contact.update!(label_list: contact.label_list - @operation.labels)
    end
  end
end
