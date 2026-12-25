# Hands what just happened to the lead rules of the account ("Regras de lead")
# and to the automatic temperature of its leads.
class CrmLeadListener < BaseListener
  def message_created(event)
    message = event.data[:message]
    return unless lead_message?(message)

    contact = message.sender.is_a?(Contact) ? message.sender : message.conversation&.contact
    return if contact.nil?

    Crm::Leads::RuleEngine.new(contact).message_received(message)
    Crm::Leads::Temperature.message_received(contact, message)
  end

  def contact_updated(event)
    contact = event.data[:contact]
    titles = added_labels(event, contact)
    Crm::Leads::RuleEngine.new(contact).labels_added(titles) if titles.any?
  end

  def conversation_updated(event)
    conversation = event.data[:conversation]
    titles = added_labels(event, conversation)
    return if titles.empty? || conversation.contact.nil?

    Crm::Leads::RuleEngine.new(conversation.contact).labels_added(titles, conversation: conversation)
  end

  # Test leads sent from the lead source settings are not leads.
  def crm_lead_received(event)
    return if event.data[:test] || event.data[:contact].nil?

    Crm::Leads::RuleEngine.new(event.data[:contact]).lead_received(event.data[:lead_source])
    Crm::Leads::Temperature.lead_received(event.data[:contact])
  end

  def crm_task_created(event)
    sync_with_card(event)
  end

  def crm_task_updated(event)
    sync_with_card(event) if event.data[:changed_attributes].intersect?(%w[stage_id contact_id])
  end

  private

  # A won or lost card moves the lead of its contact along.
  def sync_with_card(event)
    Crm::Leads::CardSync.new(event.data[:task]).perform
  end

  # Renaming a label also swaps it on every record that has it. That is not
  # someone adding a label: the old title no longer exists in the account.
  def added_labels(event, record)
    previous, current = (event.data[:changed_attributes] || {}).with_indifferent_access[:label_list]
    return [] unless previous.is_a?(Array) && current.is_a?(Array)

    removed = previous - current
    return [] if removed.any? && Label.where(account_id: record.account_id, title: removed).count < removed.size

    current - previous
  end

  # A WhatsApp group is not a lead.
  def lead_message?(message)
    message.incoming? && !message.private? && !message.conversation&.group_chat?
  end
end
