# Does the action on one item and says why when it could not.
class BulkOperations::ItemAction
  LEAD_ACTIONS = %w[set_lead_status set_lead_temperature].freeze
  ACTIONS = {
    'Contact' => %w[add_labels remove_labels block unblock ai_block ai_unblock delete] + LEAD_ACTIONS,
    'Company' => %w[delete]
  }.freeze

  def initialize(operation)
    @operation = operation
  end

  # Returns nil when it worked, or the reason: not_found, not_a_lead, online, invalid, error.
  def perform(item)
    return 'not_found' if item.nil?

    AuditLogs::Recorder.with_actor(user, nil) { act_on(item) }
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

  def act_on(item)
    return change_lead(item) if LEAD_ACTIONS.include?(@operation.action)

    item.is_a?(Company) ? Companies::DeleteJob.perform_now(company_id: item.id, user: user) : perform_on_contact(item)
    nil
  end

  def change_lead(contact)
    mark = contact.crm_lead_mark
    return 'not_a_lead' unless mark&.active

    values = @operation.lead_values
    if @operation.action == 'set_lead_status'
      mark.change_status!(values[:value], user: user, **values.slice(:lost_reason, :lost_reason_text))
    else
      mark.change_temperature!(values[:value], user: user)
    end
    nil
  end

  def user
    @user ||= User.find_by(id: @operation.user_id)
  end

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
end
