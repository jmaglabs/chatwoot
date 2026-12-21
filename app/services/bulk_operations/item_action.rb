# Does the action on one item and says why when it could not.
class BulkOperations::ItemAction
  ACTIONS = {
    'Contact' => %w[add_labels remove_labels block unblock ai_block ai_unblock delete],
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
    when 'ai_block', 'ai_unblock' then change_ai_block(contact)
    end
  end

  # "Bloquear IA" / "Liberar IA" for many contacts: the same as in the contact, with the audit log.
  def change_ai_block(contact)
    changed = if @operation.action == 'ai_block'
                CrmContactAiBlock.block!(contact, created_by: user).previously_new_record?
              else
                CrmContactAiBlock.unblock!(contact)
              end
    AuditLogs::Recorder.contact_ai_block(contact, user, nil, action: @operation.action, source: 'bulk') if changed
  end

  def user
    @user ||= User.find_by(id: @operation.user_id)
  end
end
