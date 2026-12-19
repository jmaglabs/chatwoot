require 'rails_helper'

RSpec.describe 'MCP server with a configuration access', type: :request do
  include McpAiAccessHelpers

  let(:account) { create(:account) }
  let(:access) { create(:crm_ai_mcp_access, account: account) }
  let(:agent) { create(:crm_ai_agent, account: account, name: 'Luna') }

  def ping(token)
    rpc('ping', token: token)
    response.status
  end

  describe 'who gets in' do
    it 'keeps the tools of the bot and of the configuration apart' do
      bot = create(:agent_bot, account: account, outgoing_url: nil)
      mine = tool_names
      of_the_bot = tool_names(token: bot.access_token.token)

      expect(mine).to include('get_ai_agent', 'save_ai_agent_draft')
      expect(of_the_bot).to include('list_conversations')
      expect(mine & of_the_bot).to eq([])

      of_the_bot.each do |name|
        call_tool(name)
        expect(response.parsed_body.dig('error', 'code')).to eq(-32_602)
      end
      Mcp::AiAgents::ToolDefinitions::NAMES.each do |name|
        rpc('tools/call', { name: name, arguments: {} }, token: bot.access_token.token)
        expect(response.parsed_body.dig('error', 'code')).to eq(-32_602)
      end
    end

    it 'opens nothing else in the app' do
      ["/api/v1/accounts/#{account.id}/conversations", "/api/v1/accounts/#{account.id}/contacts",
       "/api/v1/accounts/#{account.id}/crm/ai_agents", '/api/v1/profile'].each do |path|
        get path, headers: { api_access_token: access.token }
        expect(response).to have_http_status(:unauthorized)
      end
    end

    it 'refuses an invented, altered or revoked key' do
      expect(ping(access.token)).to eq(200)
      expect(ping("#{access.token}x")).to eq(401)
      expect(ping("cwai_#{'a' * 43}")).to eq(401)
      expect(ping(access.token_digest)).to eq(401)

      access.revoke!
      expect(ping(access.token)).to eq(401)
    end

    it 'stops when who created it is no longer an administrator, leaves or is deleted' do
      membership = access.created_by.account_users.find_by(account: account)
      membership.update!(role: :agent)
      expect(ping(access.token)).to eq(401)

      membership.update!(role: :administrator)
      expect(ping(access.token)).to eq(200)

      membership.destroy!
      expect(ping(access.token)).to eq(401)

      other = create(:crm_ai_mcp_access, account: account)
      User.find(other.created_by_id).destroy!
      expect(ping(other.token)).to eq(401)
    end

    it 'does not count an administrator of another account' do
      create(:account_user, account: create(:account), user: access.created_by, role: :administrator)
      access.created_by.account_users.find_by(account: account).destroy!

      expect(ping(access.token)).to eq(401)
    end

    it 'stops while the account is suspended' do
      account.update!(status: :suspended)

      expect(ping(access.token)).to eq(401)
    end

    it 'has no tools while the module is off' do
      access
      account.disable_features!('ai_agents')

      expect(tool_names).to eq([])
      expect(refusal(call_tool('get_ai_agent', agent_id: agent.id))).to include('not enabled')
      expect(refusal(call_tool('save_ai_agent_draft', agent_id: agent.id, revision: 'x', name: 'Nova'))).to include('not enabled')
      expect(agent.reload.draft).to be_nil
    end

    it 'shows the last use' do
      freeze_time
      rpc('ping')

      expect(access.reload.last_used_at).to eq(Time.current)
    end
  end

  describe 'permissions' do
    let(:off) { create(:crm_ai_mcp_access, account: account, can_save_drafts: false, can_write_articles: false) }

    it 'lists only what the administrator allowed, reading always' do
      expect(tool_names).to include('create_ai_agent', 'create_knowledge_article')
      expect(tool_names).not_to include('test_ai_agent_draft', 'publish_ai_agent_draft', 'set_inbox_ai_reply_limit')
      expect(tool_names(token: off.token)).to match_array(Mcp::AiAgents::ToolDefinitions::READING.pluck(:name))

      access.update!(can_test: true, can_publish: true)
      expect(tool_names).to match_array(Mcp::AiAgents::ToolDefinitions::NAMES)
    end

    it 'refuses a tool that is off even when it is called by name' do
      allow(Crm::AiAgents::TestRun).to receive(:new)
      calls = { 'create_ai_agent' => { name: 'x', provider: 'openai', model: 'm' },
                'save_ai_agent_draft' => { agent_id: agent.id, revision: 'x', name: 'x' },
                'create_knowledge_article' => { title: 'x', content: 'x' }, 'update_knowledge_article' => { article_id: 1, revision: 'x' },
                'test_ai_agent_draft' => { agent_id: agent.id, messages: [{ role: 'user', content: 'Oi' }] },
                'publish_ai_agent_draft' => { agent_id: agent.id, revision: 'x' },
                'set_inbox_ai_reply_limit' => { inbox_id: create(:inbox, account: account).id, reply_limit: 1, previous_reply_limit: 20 } }

      calls.each do |name, arguments|
        result = rpc('tools/call', { name: name, arguments: arguments }, token: off.token)
        expect(refusal(result)).to include('not allowed')
      end
      expect(Crm::AiAgents::TestRun).not_to have_received(:new)
      expect(Audited::Audit.where(auditable: off, action: 'mcp_call').map { |audit| audit.audited_changes['ok'] }).to eq([false] * 7)
    end

    it 'has no tool to turn on, delete, or touch keys, limits, webhooks or people' do
      # The only limit is how many answers a conversation gets in an inbox, never what the account spends.
      names = Mcp::AiAgents::ToolDefinitions::NAMES
      expect(names.grep(/enable|disable|turn|delete|remove|key|limit|webhook|user/)).to eq(['set_inbox_ai_reply_limit'])
      fields = { enabled: true, inbox_ids: [1], monthly_limit: 1, api_key: 'x' }

      fields.each do |field, value|
        arguments = { agent_id: agent.id, revision: Crm::AiAgents::Versions.revision(agent) }.merge(field => value)
        text = refusal(call_tool('save_ai_agent_draft', arguments))
        expect(text).to include('Unknown argument')
      end
    end
  end

  describe 'limits and trail' do
    def attack_request(path, headers)
      Rack::Attack::Request.new(Rack::MockRequest.env_for(path, { method: 'POST' }.merge(headers)))
    end

    it 'limits the calls of one access, however it is sent' do
      limit = Rack::Attack.throttles.fetch('mcp/ai_access').limit

      expect(limit).to eq(60)
      discriminator = Rack::Attack.throttles.fetch('mcp/ai_access').block
      bearer = attack_request('/mcp', 'HTTP_AUTHORIZATION' => "Bearer #{access.token}")
      header = attack_request('/mcp.json', 'HTTP_API_ACCESS_TOKEN' => access.token)
      bot = attack_request('/mcp', 'HTTP_AUTHORIZATION' => 'Bearer abc')

      expect(discriminator.call(bearer)).to be_present
      expect(discriminator.call(bearer)).to eq(discriminator.call(header))
      expect(discriminator.call(bearer)).not_to include(access.token)
      expect(discriminator.call(bot)).to be_nil
    end

    it 'refuses a body that is too large' do
      call_tool('create_knowledge_article', title: 'x', content: 'a' * 300.kilobytes)

      expect(response).to have_http_status(:content_too_large)
      expect(CrmKnowledgeItem.count).to eq(0)
    end

    it 'records each change with the access, the tool and the agent, never the text or the key' do
      revision = data(call_tool('get_ai_agent', agent_id: agent.id))['revision']
      call_tool('save_ai_agent_draft', agent_id: agent.id, revision: revision, instructions: 'Texto secreto das instruções')
      call_tool('save_ai_agent_draft', agent_id: agent.id, revision: 'velha', instructions: 'Texto secreto das instruções')

      audits = Audited::Audit.where(action: 'mcp_call').order(:id)
      expect(audits.map(&:audited_changes)).to eq(
        [true, false].map do |ok|
          { 'access_name' => 'Claude', 'tool' => 'save_ai_agent_draft', 'ok' => ok, 'agent_id' => agent.id, 'agent_name' => 'Luna' }
        end
      )
      expect(audits.first).to have_attributes(auditable: access, associated: account, user: nil)
      expect(Audited::Audit.all.map { |audit| audit.audited_changes.to_json }.join).not_to include('secreto')
    end

    it 'keeps the body and the key out of the log' do
      log = StringIO.new
      logger = ActiveSupport::Logger.new(log)
      Rails.logger.broadcast_to(logger)
      access
      log.truncate(0)
      ActiveRecord::Base.logger.silence(Logger::INFO) { call_tool('create_knowledge_article', title: 'Texto secreto', content: 'x') }

      expect(response).to have_http_status(:ok)
      expect(log.string).to include('/mcp')
      expect(log.string).not_to include('secreto')
      expect(log.string).not_to include(access.token)
    ensure
      Rails.logger.stop_broadcasting_to(logger)
    end
  end
end
