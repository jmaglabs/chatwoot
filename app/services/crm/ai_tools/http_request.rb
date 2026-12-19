# The request of a tool (CrmAiTool) for the arguments the AI chose:
#
# - {{name}} in the URL becomes the value, URL-encoded (it cannot change the server:
#   the model forbids {{...}} before the path);
# - GET and DELETE send the arguments not used in the URL as query parameters;
# - POST, PUT and PATCH send the JSON body template with the values in place (a string
#   that is only "{{name}}" takes the value with its type), or, without a template,
#   a JSON object with the arguments not used in the URL;
# - the secret goes as "Authorization: Bearer ..." or in the header of the tool.
#
# Arguments that are not parameters of the tool are dropped, and every value is cast to
# the type of its parameter. The secret never leaves this object except in #headers.
class Crm::AiTools::HttpRequest
  MAX_VALUE = 500
  FINITE = ->(text) { Float(text, exception: false)&.then { |number| number if number.finite? } }
  CASTS = {
    'integer' => ->(text) { FINITE.call(text)&.to_i },
    'number' => FINITE,
    'boolean' => ->(text) { ActiveModel::Type::Boolean.new.cast(text) },
    'string' => ->(text) { text.first(MAX_VALUE) }
  }.freeze

  attr_reader :arguments

  def initialize(tool, arguments)
    @tool = tool
    @arguments = clean(arguments)
  end

  # Required parameters the AI did not fill.
  def missing
    @tool.parameters.select { |item| item['required'] && @arguments[item['name']].nil? }.pluck('name')
  end

  def url
    filled = @tool.url.gsub(CrmAiTool::PLACEHOLDER) { ERB::Util.url_encode(@arguments[Regexp.last_match(1)].to_s) }
    return filled if @tool.body? || query_arguments.empty?

    uri = URI.parse(filled)
    uri.query = URI.encode_www_form(URI.decode_www_form(uri.query.to_s) + query_arguments.map { |key, value| [key, value.to_s] })
    uri.to_s
  end

  def body
    return unless @tool.body?
    return JSON.generate(unused_arguments) if @tool.body_template.blank?

    JSON.generate(fill(JSON.parse(@tool.body_template)))
  end

  def headers
    list = { 'Accept' => 'application/json, text/plain;q=0.9, */*;q=0.1' }
    list['Content-Type'] = 'application/json' if @tool.body?
    case @tool.auth_type
    when 'bearer' then list['Authorization'] = "Bearer #{@tool.secret}"
    when 'header' then list[@tool.auth_header_name] = @tool.secret.to_s
    end
    list
  end

  # Headers that must not follow a redirect to another server.
  def sensitive
    @tool.auth_type == 'header' ? [@tool.auth_header_name] : []
  end

  private

  def clean(arguments)
    given = arguments.to_h.transform_keys(&:to_s)
    @tool.parameters.each_with_object({}) do |item, kept|
      value = cast(given[item['name']], item['type'])
      kept[item['name']] = value unless value.nil?
    end
  end

  # A value that does not fit its type is left out, as if the AI had not filled it.
  def cast(value, type)
    text = value.to_s.strip
    CASTS.fetch(type, CASTS['string']).call(text) if text.present?
  end

  def used_in_url
    @used_in_url ||= @tool.placeholders_in(@tool.url)
  end

  def unused_arguments
    @arguments.except(*used_in_url)
  end

  def query_arguments
    unused_arguments.compact
  end

  # Replaces the placeholders inside the parsed template.
  def fill(node)
    case node
    when Hash then node.transform_values { |value| fill(value) }
    when Array then node.map { |value| fill(value) }
    when String then fill_string(node)
    else node
    end
  end

  def fill_string(text)
    whole = text.match(/\A#{CrmAiTool::PLACEHOLDER}\z/o)
    return @arguments[whole[1]] if whole

    text.gsub(CrmAiTool::PLACEHOLDER) { @arguments[Regexp.last_match(1)].to_s }
  end
end
