# "Aguardando resposta": conversations whose last public message (private
# notes and activities left out) came from the customer. It reads the
# messages instead of waiting_since, so threads brought in by an import
# (original created_at, no callbacks) count the same as live ones.
# The Visão geral card and the "Aguardando resposta" list both use it.
class Conversations::WaitingForReply
  INCOMING = Message.message_types[:incoming]
  ACTIVITY = Message.message_types[:activity]

  LAST_PUBLIC_MESSAGE_TYPE = <<~SQL.squish.freeze
    (SELECT m.message_type FROM messages m
     WHERE m.conversation_id = conversations.id AND m.account_id = conversations.account_id
       AND m.message_type <> #{ACTIVITY} AND m.private = false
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
            AND r.message_type NOT IN (#{INCOMING}, #{ACTIVITY}) AND r.private = false),
         '-infinity'))
  SQL

  def self.apply(conversations)
    conversations.where("#{LAST_PUBLIC_MESSAGE_TYPE} = ?", INCOMING)
  end

  # Waiting start of each conversation of a scope already narrowed by apply.
  def self.since(waiting_conversations)
    waiting_conversations.unscope(:order).pluck(Arel.sql(WAITING_SINCE)).compact
  end
end
