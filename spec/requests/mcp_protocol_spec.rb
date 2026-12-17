require 'rails_helper'

RSpec.describe 'MCP server protocol', type: :request do
  let(:account) { create(:account) }
  let(:bot) { create(:agent_bot, account: account, outgoing_url: nil) }
  let(:token) { bot.access_token.token }
  let(:auth) { { 'Authorization' => "Bearer #{token}", 'Content-Type' => 'application/json' } }

  def rpc(payload, headers: auth)
    post '/mcp', params: payload.is_a?(String) ? payload : payload.to_json, headers: headers
  end

  def modern_headers(method, name: nil)
    auth.merge('MCP-Protocol-Version' => '2026-07-28', 'Mcp-Method' => method, 'Mcp-Name' => name).compact
  end

  def modern_params(params = {})
    params.merge(_meta: { 'io.modelcontextprotocol/protocolVersion' => '2026-07-28' })
  end

  describe 'authentication' do
    it 'refuses a request without token' do
      rpc({ jsonrpc: '2.0', id: 1, method: 'ping' }, headers: { 'Content-Type' => 'application/json' })
      expect(response).to have_http_status(:unauthorized)
      expect(response.headers['WWW-Authenticate']).to include('Bearer')
    end

    it 'refuses a user token, a global bot and the hidden bot of an internal AI agent' do
      user = create(:user, account: account)
      global_bot = create(:agent_bot, account: nil)
      internal_bot = create(:agent_bot, account: account, bot_config: { 'crm_ai_agent' => 1 })

      [user, global_bot, internal_bot].each do |owner|
        rpc({ jsonrpc: '2.0', id: 1, method: 'ping' }, headers: auth.merge('Authorization' => "Bearer #{owner.access_token.token}"))
        expect(response).to have_http_status(:unauthorized)
      end
    end

    it 'accepts the api_access_token header and stops accepting a token after reset' do
      old_token = token
      rpc({ jsonrpc: '2.0', id: 1, method: 'ping' }, headers: { 'api_access_token' => old_token, 'Content-Type' => 'application/json' })
      expect(response).to have_http_status(:ok)

      bot.access_token.regenerate_token
      rpc({ jsonrpc: '2.0', id: 1, method: 'ping' }, headers: auth.merge('Authorization' => "Bearer #{old_token}"))
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'transport' do
    it 'answers GET and DELETE with 405' do
      get '/mcp', headers: auth
      expect(response).to have_http_status(:method_not_allowed)
      delete '/mcp', headers: auth
      expect(response).to have_http_status(:method_not_allowed)
    end

    it 'refuses a browser origin other than the app' do
      with_modified_env FRONTEND_URL: 'https://app.example.com' do
        rpc({ jsonrpc: '2.0', id: 1, method: 'ping' }, headers: auth.merge('Origin' => 'https://evil.example.com'))
        expect(response).to have_http_status(:forbidden)

        rpc({ jsonrpc: '2.0', id: 1, method: 'ping' }, headers: auth.merge('Origin' => 'https://app.example.com'))
        expect(response).to have_http_status(:ok)
      end
    end

    it 'answers notifications and client responses with 202 and no body' do
      rpc({ jsonrpc: '2.0', method: 'notifications/initialized' })
      expect(response).to have_http_status(:accepted)
      expect(response.body).to be_empty

      rpc({ jsonrpc: '2.0', id: 7, result: {} })
      expect(response).to have_http_status(:accepted)
    end

    it 'rejects batches and invalid JSON' do
      rpc([{ jsonrpc: '2.0', id: 1, method: 'ping' }])
      expect(response).to have_http_status(:bad_request)
      expect(response.parsed_body.dig('error', 'code')).to eq(-32_600)

      rpc('{not json')
      expect(response).to have_http_status(:bad_request)
      expect(response.parsed_body.dig('error', 'code')).to eq(-32_700)
    end
  end

  describe 'legacy clients (initialize)' do
    it 'negotiates the requested version and lists the tools' do
      rpc({ jsonrpc: '2.0', id: 1, method: 'initialize',
            params: { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 'claude-code', version: '1' } } })
      result = response.parsed_body['result']
      expect(result['protocolVersion']).to eq('2025-06-18')
      expect(result.dig('capabilities', 'tools')).to be_present
      expect(result.dig('serverInfo', 'name')).to eq('chatwoot')
      expect(response.headers['Mcp-Session-Id']).to be_nil

      rpc({ jsonrpc: '2.0', id: 2, method: 'tools/list' }, headers: auth.merge('MCP-Protocol-Version' => '2025-06-18'))
      names = response.parsed_body.dig('result', 'tools').pluck('name')
      expect(names).to include('list_conversations', 'send_message', 'handoff_to_human', 'update_contact')
    end

    it 'offers its newest legacy version for an unknown one and rejects an unsupported header' do
      rpc({ jsonrpc: '2.0', id: 1, method: 'initialize', params: { protocolVersion: '2099-01-01' } })
      expect(response.parsed_body.dig('result', 'protocolVersion')).to eq('2025-11-25')

      rpc({ jsonrpc: '2.0', id: 2, method: 'tools/list' }, headers: auth.merge('MCP-Protocol-Version' => '1900-01-01'))
      expect(response).to have_http_status(:bad_request)
      expect(response.parsed_body.dig('error', 'code')).to eq(-32_022)
    end

    it 'answers an unknown method and an unknown tool with JSON-RPC errors' do
      rpc({ jsonrpc: '2.0', id: 1, method: 'resources/list' })
      expect(response.parsed_body.dig('error', 'code')).to eq(-32_601)

      rpc({ jsonrpc: '2.0', id: 2, method: 'tools/call', params: { name: 'drop_database', arguments: {} } })
      expect(response.parsed_body.dig('error', 'code')).to eq(-32_602)
    end
  end

  describe 'current version (2026-07-28, no handshake)' do
    it 'implements server/discover and cacheable tools/list' do
      rpc({ jsonrpc: '2.0', id: 1, method: 'server/discover', params: modern_params }, headers: modern_headers('server/discover'))
      result = response.parsed_body['result']
      expect(result['supportedVersions']).to include('2026-07-28', '2025-11-25')
      expect(result['resultType']).to eq('complete')
      expect(result.dig('_meta', 'io.modelcontextprotocol/serverInfo', 'name')).to eq('chatwoot')

      rpc({ jsonrpc: '2.0', id: 2, method: 'tools/list', params: modern_params }, headers: modern_headers('tools/list'))
      result = response.parsed_body['result']
      expect(result).to include('ttlMs' => 300_000, 'cacheScope' => 'private')
      expect(result['tools']).to all(include('inputSchema'))
    end

    it 'requires the protocol headers to match the body' do
      rpc({ jsonrpc: '2.0', id: 1, method: 'tools/list', params: modern_params }, headers: auth)
      expect(response).to have_http_status(:bad_request)
      expect(response.parsed_body.dig('error', 'code')).to eq(-32_020)

      rpc({ jsonrpc: '2.0', id: 2, method: 'tools/call', params: modern_params(name: 'list_inboxes', arguments: {}) },
          headers: modern_headers('tools/call', name: 'send_message'))
      expect(response.parsed_body.dig('error', 'code')).to eq(-32_020)
    end

    it 'rejects an unsupported version and answers unknown methods with 404' do
      params = { _meta: { 'io.modelcontextprotocol/protocolVersion' => '1900-01-01' } }
      rpc({ jsonrpc: '2.0', id: 1, method: 'tools/list', params: params }, headers: modern_headers('tools/list'))
      expect(response).to have_http_status(:bad_request)
      expect(response.parsed_body.dig('error', 'data', 'supported')).to include('2026-07-28')

      rpc({ jsonrpc: '2.0', id: 2, method: 'resources/list', params: modern_params }, headers: modern_headers('resources/list'))
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'with the Robots and MCP module off' do
    before { account.disable_features!('agent_bots') }

    it 'lists no tools and refuses to run one, without touching the conversations' do
      rpc({ jsonrpc: '2.0', id: 1, method: 'tools/list' }, headers: auth.merge('MCP-Protocol-Version' => '2025-06-18'))
      expect(response.parsed_body.dig('result', 'tools')).to eq([])

      expect do
        rpc({ jsonrpc: '2.0', id: 2, method: 'tools/call', params: { name: 'list_conversations', arguments: {} } })
      end.not_to change(Audited::Audit.where(action: 'mcp_call'), :count)
      result = response.parsed_body['result']
      expect(result['isError']).to be(true)
      expect(result.dig('content', 0, 'text')).to eq('The Robots and MCP module is not enabled for this account.')
    end
  end
end
