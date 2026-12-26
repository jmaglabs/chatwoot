# The tokens the search for what is left to do (Crm::Ai::PendingAnalysis) uses, for the
# estimate of a reading: [input, output] of all the conversations given.
#
#   Crm::Ai::PendingTokens.alone(ids)               # in a call of its own for each one
#   Crm::Ai::PendingTokens.along(ids, 'anthropic')  # what it adds to a call that already
#                                                   # reads the conversation (Crm::Ai::PendingPart)
#
# alone counts the characters that call reads (the last 40 public messages, 600 characters
# each, plus the date and speaker of each line) at 3 characters per token, plus its
# instructions and answer. along counts only what is new: its instructions, the date of each
# line, the messages the reading would not take and its part of the answer.
module Crm::Ai::PendingTokens
  CHARS_PER_TOKEN = 3
  LINE_EXTRA_CHARS = 30
  SYSTEM_TOKENS = 700
  OUTPUT_TOKENS = 200
  RULES_TOKENS = 550
  DATE_TOKENS = 12
  NONE = [0, 0].freeze

  module_function

  def alone(ids)
    return NONE if ids.empty?

    analysis = Crm::Ai::PendingAnalysis
    chars, lines = measure(ids, chars: analysis::MESSAGE_CHARS)
    [((chars + (lines * LINE_EXTRA_CHARS)) / CHARS_PER_TOKEN) + (SYSTEM_TOKENS * ids.size), OUTPUT_TOKENS * ids.size]
  end

  def along(ids, provider)
    return NONE if ids.empty?

    learning = Crm::Ai::SelfLearning
    chars, = measure(ids, chars: learning::MESSAGE_CHARS, after: learning::HISTORY_LIMIT)
    _all, lines = measure(ids, chars: 0)
    tokens = Crm::Ai::ReadingTokens
    text = chars / tokens::TEXT_CHARS.fetch(provider.to_s, tokens::OTHER_TEXT_CHARS)
    [(text + (lines * DATE_TOKENS) + (RULES_TOKENS * ids.size)).round, OUTPUT_TOKENS * ids.size]
  end

  # [characters, messages] of the last public messages of these conversations, after the
  # newest ones another part already reads.
  def measure(ids, chars:, after: 0)
    query = <<~SQL.squish
      SELECT COALESCE(SUM(LEAST(LENGTH(COALESCE(recent.content, '')), :chars)), 0), COUNT(*) FROM (
        SELECT messages.content, ROW_NUMBER() OVER (PARTITION BY messages.conversation_id ORDER BY messages.id DESC) AS position
        FROM messages
        WHERE messages.conversation_id IN (:ids) AND messages.private = FALSE AND messages.message_type IN (:types)
      ) recent WHERE recent.position > :after AND recent.position <= :limit
    SQL
    values = { chars: chars, ids: ids, types: Message.message_types.values_at('incoming', 'outgoing'), after: after,
               limit: Crm::Ai::PendingAnalysis::HISTORY_LIMIT }
    ActiveRecord::Base.connection.select_rows(ActiveRecord::Base.sanitize_sql([query, values])).first.map(&:to_i)
  end
end
