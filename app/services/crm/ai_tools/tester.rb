# The "Testar" button of a tool (Agente de IA > Ferramentas): one real call with
# what is on the form, saved or not, and example values for the parameters. No AI
# takes part. A saved tool keeps its secret when the form leaves it blank, and only
# for the same server (CrmAiTool asks for it again when the server changes).
#
#   Crm::AiTools::Tester.new(account: account, attributes: { url: ... }, tool: saved_or_nil, arguments: { 'id' => '1' }).perform
#   # => { ok:, status:, http_status:, latency_ms:, content_type:, preview:, missing: }
#
# For a server MCP, discover lists the tools of the server, for the administrator to
# choose (nothing is called):
#
#   Crm::AiTools::Tester.new(account: account, attributes: { kind: 'mcp', url: ... }, tool: saved_or_nil).discover
#   # => { ok:, status:, latency_ms:, tools: [{ name:, title:, description:, input_schema:, read_only: }] }
#
# Listing needs only the address and the access of the server, not the name nor
# the description of the tool (CrmAiTool::LISTING).
#
# Raises ActiveRecord::RecordInvalid when the form is not valid, and LimitReached
# after MAX_PER_MINUTE tests of the account in a minute. Lists have their own,
# larger limit (MAX_LISTS_PER_MINUTE): they call no tool, and choosing tools
# often means listing again; LimitReached#key says which limit was reached.
class Crm::AiTools::Tester
  class LimitReached < StandardError
    attr_reader :key

    def initialize(key)
      @key = key
      super(key.to_s)
    end
  end

  MAX_PER_MINUTE = 20
  MAX_LISTS_PER_MINUTE = 60
  PREVIEW = 2_000

  def initialize(account:, attributes:, tool: nil, arguments: {})
    @account = account
    @attributes = attributes
    @tool = tool
    @arguments = arguments.to_h
  end

  def perform
    record = checked_tool(:tool_test, 'test', MAX_PER_MINUTE, :test_limit)
    report(Crm::AiTools::HttpCall.new(record, @arguments).perform)
  end

  def discover
    record = checked_tool(CrmAiTool::LISTING, 'list', MAX_LISTS_PER_MINUTE, :list_limit)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    tools = Crm::AiTools::McpClient.new(record).list_tools.filter_map { |item| listed_tool(item) }
    { ok: true, status: 'ok', latency_ms: since(started), tools: tools }
  rescue Crm::AiTools::HttpClient::Error => e
    { ok: false, status: e.code, latency_ms: since(started), tools: [] }
  end

  private

  def checked_tool(context, counter, max, limit_key)
    record = form_tool
    raise ActiveRecord::RecordInvalid, record unless record.validate(context)

    count!(counter, max, limit_key)
    record
  end

  def since(started)
    started && ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round
  end

  # A tool of the server as the screen shows it; the name must be one CrmAiTool can keep.
  def listed_tool(item)
    name = item['name'].to_s
    return unless CrmAiTool::MCP_TOOL_NAME.match?(name)

    schema = item['inputSchema'].is_a?(Hash) ? item['inputSchema'] : {}
    { name: name, title: (item['title'].presence || item.dig('annotations', 'title')).to_s.first(120).presence,
      description: item['description'].to_s.squish.first(CrmAiTool::MAX_MCP_DESCRIPTION),
      input_schema: schema, read_only: item.dig('annotations', 'readOnlyHint') == true,
      too_large: JSON.generate(schema).bytesize > CrmAiTool::MAX_MCP_SCHEMA }
  end

  # Never saved: the changes live only in this object.
  def form_tool
    record = @tool || CrmAiTool.new(account: @account)
    record.assign_attributes(@attributes)
    record
  end

  def count!(counter, max, limit_key)
    key = "crm_ai_tools:#{counter}:#{@account.id}:#{Time.current.to_i / 60}"
    count = Redis::Alfred.incr(key)
    Redis::Alfred.expire(key, 120) if count == 1
    raise LimitReached, limit_key if count > max
  end

  def report(outcome)
    body = outcome.body.to_s
    { ok: outcome.status == 'ok', status: outcome.status, http_status: outcome.http_status, latency_ms: outcome.latency_ms,
      content_type: outcome.content_type, preview: body.length > PREVIEW ? "#{body.first(PREVIEW)}…" : body.presence,
      missing: outcome.missing }
  end
end
