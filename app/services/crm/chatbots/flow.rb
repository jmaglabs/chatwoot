# Reads the JSON of a flow:
#
#   { "triggers": [{ "type": "keyword", "match": "contains", "keywords": ["preço"] }],
#     "start": "b1",
#     "blocks": [{ "id": "b1", "type": "message", "text": "Oi!", "next": "b2" }, ...] }
#
# Every exit of a block ("next", "failed_next"...) is the id of another block.
# An exit without a block passes the conversation to the AI agents of the inbox
# or, without them, to the team.
class Crm::Chatbots::Flow
  EMPTY = { 'triggers' => [], 'start' => nil, 'blocks' => [] }.freeze

  TRIGGER_TYPES = %w[keyword story_reply story_mention first_contact any_message].freeze
  KEYWORD_MATCHES = %w[contains exact starts_with].freeze
  BLOCK_TYPES = %w[message menu question condition action wait chatbot ai team end].freeze
  ACTION_TYPES = %w[add_label remove_label set_field move_stage set_team start_followup].freeze
  WAIT_UNITS = { 'seconds' => 1.second, 'minutes' => 1.minute, 'hours' => 1.hour, 'days' => 1.day }.freeze
  MAX_WAIT = 30.days
  # Messages that arrive in a shorter pause do not change the flow.
  SHORT_WAIT = 5.minutes
  # Just under 24 hours, so the WhatsApp window is still open when it ends.
  DEFAULT_TIMEOUT_MINUTES = 23 * 60
  DEFAULT_ATTEMPTS = 3

  EXITS = {
    'message' => %w[next],
    'menu' => %w[failed_next timeout_next],
    'question' => %w[next failed_next timeout_next],
    'condition' => %w[next else_next],
    'action' => %w[next],
    'wait' => %w[next reply_next]
  }.freeze
  # Exits the customer does not choose: a loop made only of these never stops.
  AUTOMATIC_EXITS = EXITS.merge('menu' => %w[timeout_next], 'question' => %w[timeout_next], 'wait' => %w[next]).freeze

  def self.wait_duration(block)
    amount = block['amount']
    unit = WAIT_UNITS[block['unit']]
    amount.is_a?(Integer) && amount.positive? && unit ? amount * unit : nil
  end

  def self.exits(block)
    exits = EXITS.fetch(block['type'], []).map { |key| block[key] }
    exits += block['options'].pluck('next') if block['type'] == 'menu'
    exits.compact_blank
  end

  def self.automatic_exits(block)
    AUTOMATIC_EXITS.fetch(block['type'], []).map { |key| block[key] }.compact_blank
  end

  def initialize(flow)
    @flow = flow || EMPTY
  end

  def triggers
    @flow['triggers'] || []
  end

  def start
    @flow['start']
  end

  def block(id)
    blocks[id]
  end

  def blocks
    @blocks ||= (@flow['blocks'] || []).index_by { |block| block['id'] }
  end
end
