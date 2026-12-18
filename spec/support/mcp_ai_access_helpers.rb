# Calls of the MCP server with a configuration access (CrmAiMcpAccess). Needs `access`.
module McpAiAccessHelpers
  def rpc(method, params = {}, token: access.token)
    post '/mcp', params: { jsonrpc: '2.0', id: 1, method: method, params: params }.to_json,
                 headers: { 'Authorization' => "Bearer #{token}", 'Content-Type' => 'application/json' }
    response.parsed_body['result']
  end

  def call_tool(name, arguments = {})
    rpc('tools/call', { name: name, arguments: arguments })
  end

  def data(result)
    expect(result['isError']).to be(false), result['content'].to_s
    result['structuredContent']
  end

  def refusal(result)
    expect(result['isError']).to be(true)
    result.dig('content', 0, 'text')
  end

  def tool_names(**)
    rpc('tools/list', **)['tools'].pluck('name')
  end
end
