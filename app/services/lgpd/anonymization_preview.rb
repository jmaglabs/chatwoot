# What the anonymization of one contact will change, in numbers, shown before
# the administrator confirms. Read-only.
class Lgpd::AnonymizationPreview
  def initialize(contact)
    @contact = contact
    @account_id = contact.account_id
  end

  def to_h
    { conversations: conversations.count, open_conversations: open_conversations,
      messages: messages.count, attachments: Attachment.where(message_id: messages.select(:id)).count,
      calls: linked(WhatsappVoiceCall).count + linked(TwilioVoiceCall).count, recordings: recordings,
      notes: Note.where(account_id: @account_id, contact_id: @contact.id).count,
      ai_memories: CrmContactMemory.where(account_id: @account_id, contact_id: @contact.id).count,
      tasks: linked(CrmTask).count, scheduled: scheduled }
  end

  def open_conversations
    conversations.where.not(status: :resolved).count
  end

  private

  def conversations
    Conversation.where(account_id: @account_id, contact_id: @contact.id)
  end

  def messages
    scope = Message.unscope(:order).where(account_id: @account_id)
    scope.where(conversation_id: conversations.select(:id)).or(scope.where(sender_type: 'Contact', sender_id: @contact.id))
  end

  def linked(model)
    scope = model.where(account_id: @account_id)
    scope.where(contact_id: @contact.id).or(scope.where(conversation_id: conversations.select(:id)))
  end

  def recordings
    linked(WhatsappVoiceCall).to_a.sum { |call| call.capture_states.size } +
      linked(TwilioVoiceCall).with_attached_recordings.sum { |call| call.recordings.size }
  end

  def scheduled
    linked(CrmFollowupRun).active.count +
      CrmOutboundMessage.where(conversation_id: conversations.select(:id)).queued.count +
      linked(CrmCampaignRecipient).where(status: %w[pending queued]).count +
      ConversationReminder.where(conversation_id: conversations.select(:id)).pending.count +
      CrmAiActionApproval.where(conversation_id: conversations.select(:id), status: 'pending').count
  end
end
