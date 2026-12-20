require 'rails_helper'

RSpec.describe CrmAiAgent do
  let(:account) { create(:account) }

  it 'follows the account by default and accepts only yes, no or the account default' do
    agent = create(:crm_ai_agent, account: account)

    expect(agent.web_search).to eq('account')
    expect(agent.web_search_provider).to be_nil
    agent.web_search = 'maybe'
    expect(agent).not_to be_valid
    expect(agent.errors[:web_search]).to include(I18n.t('crm_ai_agents.errors.web_search_invalid'))
  end

  it 'accepts only a known web search service' do
    agent = build(:crm_ai_agent, account: account, web_search: 'on', web_search_provider: 'bing')

    expect(agent.valid?).to be(false)
    expect(agent.errors[:web_search_provider]).to include(I18n.t('crm_ai_agents.errors.web_search_provider_invalid'))
  end

  it 'keeps the web search in the configuration of drafts and versions' do
    agent = create(:crm_ai_agent, account: account, web_search: 'on', web_search_provider: 'tavily')

    expect(Crm::AiAgents::Config.of(agent)).to include('web_search' => 'on', 'web_search_provider' => 'tavily')
    expect(Crm::AiAgents::Config.changed_fields({}, Crm::AiAgents::Config.of(agent))).to include('web_search', 'web_search_provider')
  end
end
