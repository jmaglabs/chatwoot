# Opens (or reuses) a conversation of the contact in the inbox chosen in a lead
# rule. No message is ever sent to the customer. Returns nil when the inbox
# cannot hold it (for example a WhatsApp inbox and a contact without phone).
#
#   Crm::Leads::ConversationOpener.new(contact, inbox).perform # => conversation or nil
class Crm::Leads::ConversationOpener
  def initialize(contact, inbox)
    @contact = contact
    @inbox = inbox
  end

  def perform
    return if @inbox.blank? || @inbox.account_id != @contact.account_id

    ActiveRecord::Base.transaction(requires_new: true) { build_conversation }
  rescue ActionController::ParameterMissing, ActiveRecord::ActiveRecordError, RuntimeError => e
    Rails.logger.info("[CRM leads] inbox #{@inbox&.id}: conversation not created (#{e.class})")
    nil
  end

  private

  def build_conversation
    contact_inbox = ContactInboxBuilder.new(contact: @contact, inbox: @inbox).perform
    raise ActiveRecord::Rollback if contact_inbox.blank?

    existing = contact_inbox.conversations.last if @inbox.lock_to_single_conversation?
    existing || Conversation.create!(
      account_id: @contact.account_id, inbox_id: @inbox.id, contact_id: @contact.id, contact_inbox_id: contact_inbox.id
    )
  end
end
