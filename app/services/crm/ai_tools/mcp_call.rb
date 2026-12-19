# Calls one allowed tool of a server MCP (CrmAiTool of kind "mcp") and says how it
# went, in the same Outcome of Crm::AiTools::HttpCall (the toolbox treats both alike).
#
#   outcome = Crm::AiTools::McpCall.new(server, 'get_order', { 'id' => '42' }).perform
#
# Only the parameters of the schema of the tool are sent (all of them when the schema
# names none), texts are cut at MAX_VALUE and the whole at MAX_ARGUMENTS.
# Statuses: ok; client_error when the server says the tool failed (isError): an answer
# the AI may use; missing_arguments; and the failure codes of HttpCall, with protocol.
class Crm::AiTools::McpCall
  MAX_VALUE = 2_000
  MAX_ARGUMENTS = 10_000

  def initialize(server, tool_name, arguments)
    @server = server
    @entry = server.mcp_tools.find { |item| item['name'] == tool_name } || {}
    @raw = arguments.to_h.deep_stringify_keys
  end

  def arguments
    @arguments ||= begin
      properties = @entry.dig('input_schema', 'properties')
      given = properties.is_a?(Hash) ? @raw.slice(*properties.keys) : @raw
      given.transform_values { |value| cut(value) }.compact
    end
  end

  # Required parameters the AI did not fill.
  def missing
    Array(@entry.dig('input_schema', 'required')).map(&:to_s).select { |name| arguments[name].nil? || arguments[name] == '' }
  end

  def perform
    return outcome(Crm::AiTools::HttpCall::MISSING) if missing.any?
    return outcome('protocol') if @entry.empty? || JSON.generate(arguments).bytesize > MAX_ARGUMENTS

    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    result = Crm::AiTools::McpClient.new(@server).call_tool(@entry['name'], arguments)
    outcome(result['isError'] == true ? 'client_error' : 'ok', started, text_of(result))
  rescue Crm::AiTools::HttpClient::Error => e
    outcome(e.code, started)
  end

  private

  def cut(value)
    case value
    when String then value.strip.first(MAX_VALUE)
    when Hash then value.transform_values { |item| cut(item) }
    when Array then value.map { |item| cut(item) }
    else value
    end
  end

  # The text parts of the answer; structured content when there is no text.
  def text_of(result)
    parts = Array(result['content']).grep(Hash).filter_map do |item|
      case item['type']
      when 'text' then item['text'].to_s
      when 'resource' then item.dig('resource', 'text').to_s.presence
      else "[#{item['type']}]"
      end
    end
    parts << JSON.generate(result['structuredContent']) if parts.empty? && result['structuredContent'].present?
    parts.join("\n\n")
  end

  def outcome(status, started = nil, body = nil)
    latency = started && ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round
    Crm::AiTools::HttpCall::Outcome.new(status: status, http_status: nil, latency_ms: latency, content_type: body && 'text/plain',
                                        body: body, missing: (missing if status == Crm::AiTools::HttpCall::MISSING))
  end
end
