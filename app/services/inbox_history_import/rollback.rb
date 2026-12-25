# Undoes one import batch, using only the records marked with additional_attributes['import']['batch'].
# Live conversations that only received imported messages stay; only the imported messages leave them.
# Contacts created by the batch are removed only when no conversation is left with them.
class InboxHistoryImport::Rollback
  def initialize(account:, batch:, logger: Rails.logger)
    @account = account
    @batch = batch.to_s
    @logger = logger
  end

  def plan
    {
      conversations: created_conversations.count,
      messages: imported_messages.count,
      attachments: Attachment.where(message_id: imported_messages.select(:id)).count,
      contacts: batch_contacts.where.not(id: @account.conversations.where.not(id: created_conversations.select(:id)).select(:contact_id)).count
    }
  end

  def perform!
    counts = plan
    ActiveRecord::Base.transaction do
      Attachment.where(message_id: imported_messages.select(:id)).find_each(&:destroy!)
      imported_messages.delete_all
      delete_empty_conversations
      delete_unused_contacts
    end
    @logger.info("[inbox_history_import] lote #{@batch} desfeito: #{counts.to_json}")
    counts
  end

  private

  # Conversations created by the batch that kept no message (a live message keeps the conversation).
  def delete_empty_conversations
    remaining = Message.unscoped.where(conversation_id: created_conversations.select(:id)).select(:conversation_id)
    ids = created_conversations.where.not(id: remaining).pluck(:id)
    ActsAsTaggableOn::Tagging.where(taggable_type: 'Conversation', taggable_id: ids).delete_all
    Conversation.where(id: ids).delete_all
  end

  def delete_unused_contacts
    ids = batch_contacts.where.not(id: @account.conversations.select(:contact_id)).pluck(:id)
    # The blacklist entry of a contact without phone (INVALID_PHONE=import) goes with it: it blocked only that contact.
    ContactBlacklistEntry.where(account_id: @account.id, contact_id: ids, reason: InboxHistoryImport::Importer::INVALID_PHONE_REASON).delete_all
    ContactInbox.where(contact_id: ids).delete_all
    Contact.where(id: ids).delete_all
  end

  def batch_condition
    ["additional_attributes -> 'import' ->> 'source' = ? AND additional_attributes -> 'import' ->> 'batch' = ?",
     InboxHistoryImport::SOURCE, @batch]
  end

  def imported_messages
    Message.unscoped.where(account_id: @account.id).where(*batch_condition)
  end

  def created_conversations
    @account.conversations.where(*batch_condition)
  end

  def batch_contacts
    @account.contacts.where(*batch_condition)
  end
end
