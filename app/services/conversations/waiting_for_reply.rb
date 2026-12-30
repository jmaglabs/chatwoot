# "Não atendidas" and "Aguardando resposta": conversations whose last public
# message came from the customer. Private notes, activities and the automatic
# notices (greeting, out of office, "Seja notificado por e-mail", "já encaminhei
# sua conversa") are left out, because nobody answered the customer with them.
# The CSAT survey counts as ours:
# it goes out when the conversation closes. It reads the messages instead of
# waiting_since, so threads brought in by an import (original created_at, no
# callbacks) count the same as live ones.
# The screen applies the same rule in store/modules/conversations/helpers.js.
class Conversations::WaitingForReply
  INCOMING = Message.message_types[:incoming]
  ACTIVITY = Message.message_types[:activity]
  TEMPLATE = Message.message_types[:template]
  CSAT = Message.content_types[:input_csat]
  # Crm::AiAgents::StillWaiting marks its notice. LIKE, so that no old row has to be valid JSON.
  STILL_WAITING = %('%"#{Crm::AiAgents::StillWaiting::PAYLOAD_KEY}":true%').freeze

  LAST_PUBLIC_MESSAGE_TYPE = <<~SQL.squish.freeze
    (SELECT m.message_type FROM messages m
     WHERE m.conversation_id = conversations.id AND m.account_id = conversations.account_id
       AND m.message_type <> #{ACTIVITY} AND m.private = false
       AND (m.message_type <> #{TEMPLATE} OR m.content_type = #{CSAT})
       AND COALESCE(m.content_attributes #>> '{}', '') NOT LIKE #{STILL_WAITING}
     ORDER BY m.created_at DESC, m.id DESC LIMIT 1)
  SQL

  # Since when the customer waits: the first of their messages after the
  # last public reply of the team (or of the AI).
  WAITING_SINCE = <<~SQL.squish.freeze
    (SELECT MIN(m.created_at) FROM messages m
     WHERE m.conversation_id = conversations.id AND m.account_id = conversations.account_id
       AND m.message_type = #{INCOMING}
       AND m.created_at > COALESCE(
         (SELECT MAX(r.created_at) FROM messages r
          WHERE r.conversation_id = conversations.id AND r.account_id = conversations.account_id
            AND r.message_type NOT IN (#{INCOMING}, #{ACTIVITY}) AND r.private = false
            AND (r.message_type <> #{TEMPLATE} OR r.content_type = #{CSAT})
            AND COALESCE(r.content_attributes #>> '{}', '') NOT LIKE #{STILL_WAITING}),
         '-infinity'))
  SQL

  def self.apply(conversations)
    conversations.where("#{LAST_PUBLIC_MESSAGE_TYPE} = ?", INCOMING)
  end

  # For one conversation whose last chat message is at hand: only an automatic
  # notice hides who wrote before it.
  def self.waiting?(conversation, last_message)
    return false if last_message.nil?
    return last_message.incoming? unless automatic_notice?(last_message)

    apply(Conversation.where(id: conversation.id)).exists?
  end

  def self.automatic_notice?(message)
    return true if message.content_attributes[Crm::AiAgents::StillWaiting::PAYLOAD_KEY]

    message.template? && !message.input_csat?
  end
  private_class_method :automatic_notice?

  # Waiting start of each conversation of a scope already narrowed by apply.
  def self.since(waiting_conversations)
    waiting_conversations.unscope(:order).pluck(Arel.sql(WAITING_SINCE)).compact
  end
end
