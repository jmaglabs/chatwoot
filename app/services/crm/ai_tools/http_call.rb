# Calls a tool (CrmAiTool) once and says how it went. Used by the agents
# (Crm::AiTools::HttpTool) and by the "Testar" button (Crm::AiTools::Tester).
#
#   outcome = Crm::AiTools::HttpCall.new(tool, { 'cpf' => '...' }).perform
#   outcome.failed? # the other system could not answer: a person takes over
#
# The body is kept even for a failure, for the test screen of the administrator; the
# agent never gives it to the model then.
#
# Statuses:
#   ok            2xx;
#   client_error  another 4xx (not found, invalid data...): an answer the AI may use;
#   missing_arguments  nothing was sent: the AI must first ask the customer;
#   failure codes the call did not work, nothing in it may be used:
#     unsafe_url, timeout, connection, too_large, not_text, redirect,
#     unauthorized (401, 403), rate_limited (429), server_error (5xx),
#     protocol (a server MCP answered something that is not MCP, Crm::AiTools::McpClient).
class Crm::AiTools::HttpCall
  MISSING = 'missing_arguments'.freeze
  FAILURES = %w[unsafe_url timeout connection too_large not_text redirect unauthorized rate_limited server_error protocol].freeze

  Outcome = Data.define(:status, :http_status, :latency_ms, :content_type, :body, :missing) do
    def failed?
      FAILURES.include?(status)
    end
  end

  def initialize(tool, arguments)
    @tool = tool
    @request = Crm::AiTools::HttpRequest.new(tool, arguments)
  end

  def perform
    return outcome(MISSING) if @request.missing.any?

    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    response = client.perform
    outcome(status_of(response.status), response, started)
  rescue Crm::AiTools::HttpClient::Error => e
    outcome(e.code, nil, started)
  end

  private

  def client
    Crm::AiTools::HttpClient.new(method: @tool.http_method, url: @request.url, headers: @request.headers, body: @request.body,
                                 sensitive: @request.sensitive)
  end

  def status_of(code)
    case code
    when 200..299 then 'ok'
    when 401, 403 then 'unauthorized'
    when 429 then 'rate_limited'
    when 400..499 then 'client_error'
    else 'server_error'
    end
  end

  def outcome(status, response = nil, started = nil)
    latency = started && ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round
    Outcome.new(status: status, http_status: response&.status, latency_ms: latency, content_type: response&.content_type,
                body: response&.body, missing: (@request.missing if status == MISSING))
  end
end
