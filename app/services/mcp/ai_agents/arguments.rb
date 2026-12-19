# Checks the arguments of a tool against its own input schema and returns them with string keys.
# An unknown argument is refused, so that the AI never believes that something it sent was applied.
class Mcp::AiAgents::Arguments
  TYPES = {
    'string' => ->(value) { value.is_a?(String) },
    'integer' => ->(value) { value.is_a?(Integer) },
    'boolean' => ->(value) { [true, false].include?(value) },
    'array' => ->(value) { value.is_a?(Array) },
    'object' => ->(value) { value.is_a?(Hash) },
    'null' => lambda(&:nil?)
  }.freeze

  def self.check!(tool, arguments)
    schema = Mcp::AiAgents::ToolDefinitions::ALL.fetch(tool)[:inputSchema]
    arguments = arguments.is_a?(Hash) ? arguments.deep_stringify_keys : {}
    new(schema).check!(arguments)
    arguments
  end

  def initialize(schema)
    @properties = schema[:properties].stringify_keys
    @required = schema[:required].to_a
  end

  def check!(arguments)
    unknown = arguments.keys - @properties.keys
    refuse("Unknown argument: #{unknown.join(', ')}. Known: #{@properties.keys.join(', ').presence || 'none'}.") if unknown.any?
    missing = @required.reject { |key| arguments.key?(key) }
    refuse("Missing argument: #{missing.join(', ')}.") if missing.any?

    arguments.each { |key, value| check_value!(key, value, @properties[key]) }
  end

  private

  def check_value!(key, value, rule)
    check_type!(key, value, Array(rule[:type]))
    return if value.nil?

    refuse("#{key} must be one of: #{rule[:enum].join(', ')}.") if rule[:enum]&.exclude?(value)
    check_text!(key, value, rule) if value.is_a?(String)
    check_items!(key, value, rule) if value.is_a?(Array)
  end

  def check_type!(key, value, types)
    refuse("#{key} must be #{types.join(' or ')}.") unless types.any? { |type| TYPES.fetch(type).call(value) }
  end

  def check_text!(key, value, rule)
    refuse("#{key} has #{value.length} characters; the limit is #{rule[:maxLength]}.") if rule[:maxLength] && value.length > rule[:maxLength]
    refuse("#{key} has an invalid character.") if value.include?("\u0000") || !value.valid_encoding?
  end

  def check_items!(key, value, rule)
    limit = rule[:maxItems] || 100
    refuse("#{key} can have up to #{limit} items.") if value.size > limit

    value.each do |item|
      check_value!("#{key} item", item, rule[:items])
      self.class.new(rule[:items]).check!(item) if item.is_a?(Hash)
    end
  end

  def refuse(message)
    raise Mcp::Tools::Error, message
  end
end
