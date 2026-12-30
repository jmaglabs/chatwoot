# Conversations for the specs of the Curador de conhecimento: one customer
# message and, unless human_reply is false, a public reply of a person.
module SelfLearningConversations
  def learning_conversation(account, at: 1.hour.ago, human_reply: true, inbox: nil, imported: false)
    inbox ||= create(:inbox, account: account)
    conversation = create(:conversation, account: account, inbox: inbox)
    create(:message, conversation: conversation, account: account, inbox: inbox, content: '[TESTE] Vocês trocam?')
    reply_to(conversation, imported: imported) if human_reply
    conversation.update_columns(last_activity_at: at, last_message_at: at, updated_at: at) # rubocop:disable Rails/SkipsModelValidations
    conversation
  end

  def reply_to(conversation, imported: false)
    message = build(:message, conversation: conversation, account: conversation.account, inbox: conversation.inbox,
                              message_type: :outgoing, content: '[TESTE] Trocamos em até 30 dias com a nota.')
    if imported
      message.sender = nil
      message.additional_attributes = { 'import' => { 'source' => 'teste' } }
    end
    message.save!
  end
end

RSpec.configure { |config| config.include SelfLearningConversations }
