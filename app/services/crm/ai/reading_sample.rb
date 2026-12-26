# How much text a reading of the Curador e Auditor would send to the AI, for its
# estimate: up to SIZE of its conversations, spread evenly over them, with the messages and
# characters Crm::Ai::SelfLearning reads of each. Conversations where the customer
# never wrote (Crm::Ai::CustomerSpeech) are measured apart: they are not rated.
# Without conversations, typical ones.
#
#   sample = Crm::Ai::ReadingSample.new(conversations) # a relation, with its order and limit
#   sample.rated_share # => 0.55, of the conversations with the customer's words
#   sample.average(true) # => { chars: 3_200, messages: 21 }, with the customer's words
class Crm::Ai::ReadingSample
  SIZE = 500
  TYPICAL = { chars: 3_000, messages: 20 }.freeze

  def initialize(conversations)
    @conversations = conversations
  end

  def size
    ids.size
  end

  # How many of all the conversations, not only of the sample, have only the company's words.
  def no_customer
    @no_customer ||= size.zero? ? 0 : Crm::Ai::CustomerSpeech.without(Conversation.where(id: @conversations.select(:id))).count
  end

  def rated_share
    size.zero? ? 1.0 : (size - no_customer) / size.to_f
  end

  # Ids of the conversations measured.
  def sampled_ids
    @sampled_ids ||= ids.size <= SIZE ? ids : Array.new(SIZE) { |index| ids[(index * ids.size / SIZE.to_f).floor] }
  end

  def average(customer)
    found = rows.select { |row| row['customer'] == customer }
    return TYPICAL if found.empty?

    TYPICAL.keys.index_with { |key| found.sum { |row| row[key.to_s] } / found.size.to_f }
  end

  private

  def ids
    @ids ||= @conversations.pluck(:id)
  end

  def rows
    @rows ||= sampled_ids.empty? ? [] : ActiveRecord::Base.connection.select_all(sql).to_a
  end

  # As Crm::Ai::SelfLearning#history: the last public messages with text.
  def sql
    query = <<~SQL.squish
      SELECT recent.conversation_id, COUNT(*) AS messages, SUM(LEAST(LENGTH(recent.content), :chars)) AS chars, EXISTS (
        SELECT 1 FROM messages said
        WHERE said.conversation_id = recent.conversation_id AND said.private = FALSE AND said.message_type = :incoming
      ) AS customer
      FROM (
        SELECT messages.conversation_id, messages.content,
               ROW_NUMBER() OVER (PARTITION BY messages.conversation_id ORDER BY messages.id DESC) AS position
        FROM messages
        WHERE messages.conversation_id IN (:ids) AND messages.private = FALSE AND messages.message_type IN (:types)
          AND messages.content <> ''
      ) recent WHERE recent.position <= :limit GROUP BY recent.conversation_id
    SQL
    types = Message.message_types.values_at('incoming', 'outgoing')
    ActiveRecord::Base.sanitize_sql([query, { chars: Crm::Ai::SelfLearning::MESSAGE_CHARS, limit: Crm::Ai::SelfLearning::HISTORY_LIMIT,
                                              ids: sampled_ids, types: types, incoming: types.first }])
  end
end
