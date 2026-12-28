# Contacts that already match a rule and have no lead mark yet. Used only when
# an administrator asks to apply a rule to old contacts: first the count, then
# the marks (no cards are created).
class Crm::Leads::ExistingContacts
  BATCH_SIZE = 500
  AD_CHANNELS = %w[Channel::Whatsapp Channel::TwilioSms Channel::Instagram Channel::FacebookPage].freeze

  def initialize(rule)
    @rule = rule
    @account = rule.account
  end

  def contacts
    return Contact.none if @rule.incomplete?

    marked = CrmLeadMark.where(account_id: @account.id).select(:contact_id)
    matching_contacts.where.not(id: marked)
  end

  delegate :count, to: :contacts

  def mark_all
    return unless AccountModules.enabled?(@account, 'crm_leads')

    attributes = CrmLeadMark.rule_attributes(@rule).merge(account_id: @account.id)
    contacts.in_batches(of: BATCH_SIZE) do |batch|
      now = Time.current
      rows = batch.pluck(:id).map { |contact_id| attributes.merge(contact_id: contact_id, marked_at: now, status_changed_at: now) }
      CrmLeadMark.insert_all(rows, unique_by: :contact_id) if rows.any? # rubocop:disable Rails/SkipsModelValidations
    end
  end

  private

  def matching_contacts
    case @rule.condition_type
    when 'whatsapp_ad' then senders_of(ad_messages)
    when 'inbox' then senders_of(customer_messages.where(inbox_id: @rule.inbox_id))
    when 'label' then labelled_contacts
    when 'lead_source' then lead_source_contacts
    when 'first_message' then senders_of(matching_first_messages)
    when 'whatsapp_flow' then senders_of(flow_answers)
    end
  end

  def customer_messages
    Message.incoming.where(account_id: @account.id, sender_type: 'Contact').reorder(nil)
  end

  def senders_of(messages)
    @account.contacts.where(id: messages.select(:sender_id))
  end

  def ad_messages
    customer_messages.where(inbox_id: @account.inboxes.where(channel_type: AD_CHANNELS).select(:id)).with_ad_referral
  end

  def labelled_contacts
    title = @rule.label.title
    conversations = @account.conversations.tagged_with(title).reorder(nil).select(:contact_id)
    @account.contacts.where(id: @account.contacts.tagged_with(title).select(:id)).or(@account.contacts.where(id: conversations))
  end

  def lead_source_contacts
    events = CrmLeadSourceEvent.status_accepted.where(account_id: @account.id)
    events = events.where(lead_source_id: @rule.lead_source_id) unless @rule.any_lead_source?
    @account.contacts.where(id: events.select(:contact_id))
  end

  def flow_answers
    customer_messages.where(inbox_id: @rule.whatsapp_flow.inbox_id)
                     .where("(messages.content_attributes #>> '{}')::jsonb #>> '{whatsapp_flow_response,whatsapp_flow_id}' = ?",
                            @rule.whatsapp_flow_id.to_s)
  end

  def matching_first_messages
    first_ids = customer_messages.group(:sender_id).select('MIN(messages.id)')
    customer_messages.where(id: first_ids).where('messages.content ILIKE ?', "%#{Message.sanitize_sql_like(@rule.keyword)}%")
  end
end
