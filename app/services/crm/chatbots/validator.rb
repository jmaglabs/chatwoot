# Checks a flow before it goes live. Returns `{ block_id:, message: }` hashes
# (block_id is nil for problems of the whole flow), in the current language, so
# the editor can show each problem on its block. A draft only needs the right
# shape: it may be half done.
class Crm::Chatbots::Validator
  include Crm::Chatbots::BlockValidation
  include Crm::Chatbots::ContentValidation
  include Crm::Chatbots::MessageValidation

  MAX_BLOCKS = 200
  MAX_BYTES = 400.kilobytes
  MAX_TRIGGERS = 10
  KEYWORDS = (1..50)
  KEYWORD_MAX = 60
  ID_FORMAT = /\A[A-Za-z0-9_-]{1,40}\z/
  # Where a block sits on the editor board, in pixels. Optional.
  POSITION_LIMIT = 1_000_000

  # chatbot: the owner of the files of the message blocks.
  def initialize(flow, account:, chatbot: nil)
    @flow = flow
    @account = account
    @chatbot = chatbot
    @errors = []
  end

  # Enough to save a draft and open it in the editor.
  def shape_errors
    @errors = []
    check_shape
    @errors
  end

  # Everything a customer needs. Empty: it can be published.
  def errors
    return @errors if shape_errors.any?

    check_triggers
    check_blocks
    @errors
  end

  # Enough to try it on the editor: everything but how it starts.
  def test_errors
    return @errors if shape_errors.any?

    check_blocks
    @errors
  end

  private

  def check_blocks
    @blocks.each { |block| check_block(block) }
    check_start
    check_loops if @errors.empty?
  end

  def check_shape
    return add(nil, :shape) unless flow_shape?
    return add(nil, :too_big) if @flow.to_json.bytesize > MAX_BYTES

    @blocks = @flow['blocks']
    add(nil, :too_many_blocks, max: MAX_BLOCKS) if @blocks.size > MAX_BLOCKS
    add(nil, :shape) unless @blocks.all? { |block| block_shape?(block) } && @blocks.pluck('id').uniq.size == @blocks.size
  end

  def flow_shape?
    @flow.is_a?(Hash) && objects?(@flow['blocks']) && objects?(@flow['triggers'])
  end

  def block_shape?(block)
    block['id'].is_a?(String) && block['id'].match?(ID_FORMAT) && Crm::Chatbots::Flow::BLOCK_TYPES.include?(block['type']) &&
      position?(block['position'])
  end

  def position?(position)
    return true if position.nil?

    position.is_a?(Hash) && position.keys.sort == %w[x y] &&
      position.values.all? { |value| value.is_a?(Numeric) && value.finite? && value.abs <= POSITION_LIMIT }
  end

  def objects?(list)
    list.is_a?(Array) && list.all?(Hash)
  end

  def check_triggers
    triggers = @flow['triggers']
    return add(nil, :no_trigger) if triggers.empty?

    add(nil, :too_many_triggers, max: MAX_TRIGGERS) if triggers.size > MAX_TRIGGERS
    triggers.each { |trigger| check_trigger(trigger) }
  end

  def check_trigger(trigger)
    return add(nil, :shape) unless Crm::Chatbots::Flow::TRIGGER_TYPES.include?(trigger['type'])
    return if trigger['type'] != 'keyword' || keywords?(trigger['keywords'], trigger['match'])

    add(nil, :keywords, max: KEYWORD_MAX)
  end

  def keywords?(words, match)
    Crm::Chatbots::Flow::KEYWORD_MATCHES.include?(match) && words.is_a?(Array) && KEYWORDS.cover?(words.size) &&
      words.all? { |word| text?(word, KEYWORD_MAX) && word.match?(/[^[[:punct:]][[:space:]]]/) }
  end

  def check_start
    return add(nil, :empty) if @blocks.empty?

    add(nil, :no_start) unless by_id.key?(@flow['start'])
  end

  def by_id
    @by_id ||= @blocks.index_by { |block| block['id'] }
  end

  # A path that comes back to the same block without the customer choosing it
  # would never stop.
  def check_loops
    visited = {}
    @blocks.each do |block|
      found = loop_from(block['id'], visited)
      return add(found, :loop) if found
    end
  end

  # Depth first, without recursion. visited: id => :open (on the path) or :done.
  def loop_from(start, visited)
    stack = [[start, :enter]]
    until stack.empty?
      id, step = stack.pop
      next visited[id] = :done if step == :leave
      return id if visited[id] == :open
      next if visited[id]

      visited[id] = :open
      stack << [id, :leave]
      stack.concat(Crm::Chatbots::Flow.automatic_exits(by_id[id]).map { |exit| [exit, :enter] })
    end
    nil
  end

  def text?(value, max)
    value.is_a?(String) && value.present? && value.length <= max
  end

  def add(block_id, key, **)
    @errors << { block_id: block_id, message: I18n.t("crm_chatbots.errors.#{key}", **) }
    nil
  end
end
