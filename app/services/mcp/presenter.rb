# Forma enxuta dos registros devolvidos pelas ferramentas MCP: só o que o robô
# precisa para atender (sem tokens, IPs ou dados de outras caixas).
module Mcp::Presenter
  module_function

  def inbox(inbox)
    { id: inbox.id, name: inbox.name, channel_type: inbox.channel_type }
  end

  def conversation(conversation)
    {
      conversation_id: conversation.display_id,
      inbox_id: conversation.inbox_id,
      status: conversation.status,
      contact: conversation.contact && { id: conversation.contact.id, name: conversation.contact.name },
      assignee: conversation.assignee && { id: conversation.assignee.id, name: conversation.assignee.available_name },
      team: conversation.team && { id: conversation.team.id, name: conversation.team.name },
      labels: conversation.label_list,
      last_activity_at: conversation.last_activity_at&.iso8601
    }
  end

  def message(message)
    {
      id: message.id,
      type: message.message_type,
      private: message.private,
      content: message.content,
      sender: message.sender && { type: message.sender_type, name: sender_name(message.sender) },
      attachments: message.attachments.map { |attachment| { file_type: attachment.file_type } },
      created_at: message.created_at.iso8601
    }
  end

  def contact(contact)
    {
      id: contact.id, name: contact.name, email: contact.email, phone_number: contact.phone_number,
      identifier: contact.identifier, custom_attributes: contact.custom_attributes || {}
    }
  end

  def sender_name(sender)
    sender.respond_to?(:available_name) ? sender.available_name : sender.name
  end
end
