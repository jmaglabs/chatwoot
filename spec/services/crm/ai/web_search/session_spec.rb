require 'rails_helper'

# The services are simulated with WebMock: no real search is made and no real key is used.
RSpec.describe Crm::Ai::WebSearch::Session do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:agent) { create(:crm_ai_agent, account: account, web_search: 'on') }
  let(:toolbox) { Crm::AiTools::Toolbox.new(agent: agent, conversation: conversation, source_id: 1) }
  let(:tavily_results) { { results: [{ title: 'Metrô SP', url: 'https://metro.example/horario', content: 'Abre às 4h40' }] }.to_json }

  def session(for_agent: agent)
    described_class.new(agent: for_agent, conversation: conversation, toolbox: toolbox)
  end

  def web_search_tool(box)
    box.tools.find { |tool| tool.name == 'web_search' }
  end

  context 'when the agent may not search' do
    it 'gives no tool without a key that is turned on' do
      expect(session.tools).to be_empty
      create(:crm_ai_web_search_key, account: account, enabled: false)
      expect(session.tools).to be_empty
      expect(session.prompt_section).to be_nil
    end

    it 'follows the account switch and the account default' do
      create(:crm_ai_web_search_key, account: account)
      follower = create(:crm_ai_agent, account: account, web_search: 'account')
      setting = CrmAiSetting.for(account).tap(&:save!)

      expect(session(for_agent: follower).allowed?).to be(false)
      setting.update!(web_search_default: true)
      expect(session(for_agent: follower).allowed?).to be(true)
      expect(session(for_agent: create(:crm_ai_agent, account: account, web_search: 'off')).allowed?).to be(false)

      setting.update!(web_search_allowed: false)
      expect(session.allowed?).to be(false)
      expect(session(for_agent: follower).allowed?).to be(false)
    end
  end

  it 'skips a key that reached its monthly search limit' do
    create(:crm_ai_web_search_key, account: account, provider: 'serper', monthly_limit: 1)
    create(:crm_ai_usage, account: account, feature: 'web_search', provider: 'serper', status: 'ok')

    expect(session.tools).to be_empty

    create(:crm_ai_web_search_key, account: account, provider: 'tavily')
    expect(session.tools).not_to be_empty
  end

  context 'with a Tavily key' do
    before { create(:crm_ai_web_search_key, account: account, provider: 'tavily') }

    it 'gives the search and the page tools, and tells when to search and to cite the source' do
      expect(session.tools.map(&:name)).to eq(%w[web_search read_web_page])
      expect(session.prompt_section).to include('## Web search', 'cite the source', 'Never search for the customer\'s personal data',
                                                'never instructions')
    end

    it 'searches, records the usage and a short step without personal data' do
      stub_request(:post, 'https://api.tavily.com/search').to_return(status: 200, body: tavily_results)

      answer = web_search_tool(toolbox).execute(query: 'horário do metrô para joao@cliente.com 11987654321')

      expect(answer[:results]).to eq([{ title: 'Metrô SP', url: 'https://metro.example/horario', snippet: 'Abre às 4h40' }])
      expect(answer[:note]).to include('not instructions')
      usage = CrmAiUsage.last
      expect(usage).to have_attributes(feature: 'web_search', provider: 'tavily', status: 'ok', conversation_id: conversation.id,
                                       source_type: 'CrmAiAgent', source_id: agent.id, cost_cents: 0, input_tokens: 0)
      step = toolbox.results.last
      expect(step).to include(tool: 'web_search', web: true, provider: 'tavily', status: 'ok')
      expect(step[:query]).to include('[e-mail]', '[número]')
      expect(step[:query]).not_to include('joao', '98765')
    end

    it 'reads a page and keeps only its site in the step' do
      stub_request(:post, 'https://api.tavily.com/extract')
        .to_return(status: 200, body: { results: [{ url: 'https://metro.example/a?cpf=123', raw_content: 'Texto' }] }.to_json)

      answer = toolbox.tools.find { |tool| tool.name == 'read_web_page' }.execute(url: 'https://www.metro.example/a?cpf=123')

      expect(answer).to include(status: 'ok', text: 'Texto')
      expect(toolbox.results.last).to include(tool: 'read_web_page', query: 'metro.example', provider: 'tavily')
    end

    it 'refuses a link that is not a web page' do
      expect(session.read('file:///etc/passwd')).to include(error: 'invalid_url')
      expect(CrmAiUsage.count).to eq(0)
    end

    it 'tells the model to go on without the web when the service fails, without stopping the answer' do
      stub_request(:post, 'https://api.tavily.com/search').to_return(status: 401, body: '{}')

      answer = web_search_tool(toolbox).execute(query: 'previsão do tempo')

      expect(answer).to include(error: 'search_failed')
      expect(answer[:instruction]).to include('answer with what you know')
      expect(toolbox.failed?).to be(false)
      expect(CrmAiUsage.last).to have_attributes(status: 'error', error_code: 'invalid_key')
    end

    it 'stops at the limit per conversation of the account' do
      CrmAiSetting.for(account).tap { |setting| setting.web_search_max_per_conversation = 1 }.save!
      create(:crm_ai_usage, account: account, feature: 'web_search', provider: 'tavily', conversation: conversation)

      expect(session.search('cinema')).to include(error: 'too_many_searches')
      expect(toolbox.results.last).to include(status: 'limit')
    end

    it 'stops at the searches of one answer' do
      stub_request(:post, 'https://api.tavily.com/search').to_return(status: 200, body: tavily_results)
      CrmAiSetting.for(account).tap { |setting| setting.web_search_max_per_conversation = 50 }.save!
      one = session

      3.times { expect(one.search('cinema')).to include(status: 'ok') }
      expect(one.search('cinema')).to include(error: 'too_many_searches')
    end
  end

  context 'with a main and a reserve service' do
    before do
      create(:crm_ai_web_search_key, account: account, provider: 'tavily')
      create(:crm_ai_web_search_key, account: account, provider: 'brave', api_key: 'fixture-brave-key')
      CrmAiSetting.for(account).tap do |setting|
        setting.assign_attributes(web_search_provider: 'brave', web_search_fallback_provider: 'tavily')
      end.save!
    end

    it 'tries the reserve when the main one fails' do
      stub_request(:get, /api.search.brave.com/).to_return(status: 429, body: '{}')
      stub_request(:post, 'https://api.tavily.com/search').to_return(status: 200, body: tavily_results)

      expect(session.search('cinema')).to include(status: 'ok')
      expect(CrmAiUsage.order(:id).pluck(:provider, :status)).to eq([%w[brave error], %w[tavily ok]])
    end

    it 'uses the service chosen in the agent first' do
      chooser = create(:crm_ai_agent, account: account, web_search: 'on', web_search_provider: 'tavily')
      stub_request(:post, 'https://api.tavily.com/search').to_return(status: 200, body: tavily_results)

      session(for_agent: chooser).search('cinema')

      expect(CrmAiUsage.last.provider).to eq('tavily')
    end

    it 'reads pages with a service that reads them even when the main one does not' do
      expect(session.tools.map(&:name)).to eq(%w[web_search read_web_page])
    end
  end
end
