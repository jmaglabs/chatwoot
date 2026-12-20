require 'rails_helper'

# The language, the tone and the web search of Configurações da IA in the prompt of an agent. No AI is called.
RSpec.describe Crm::AiAgents::Prompt do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:agent) { create(:crm_ai_agent, account: account, web_search: 'on') }
  let(:actions) { instance_double(Crm::AiAgents::Actions, tools: [], prompt_section: nil, case_tool?: false) }
  let(:context) { instance_double(Crm::Ai::Context, sections: []) }
  let(:history) { [{ role: 'user', content: 'Oi' }] }

  def request_for(toolbox = nil)
    described_class.new(agent: agent, actions: actions, context: context, toolbox: toolbox).request(history)
  end

  it 'answers in the language of the customer with a polite tone by default' do
    expect(request_for[:system]).to include("Answer in the customer's language, briefly, with a polite tone.")
  end

  it 'uses the language and the tone of the account, and lets the instructions win' do
    CrmAiSetting.for(account).tap { |setting| setting.assign_attributes(agent_language: 'pt-BR', agent_tone: 'friendly') }.save!

    expect(request_for[:system]).to include('Answer in Brazilian Portuguese, unless the customer writes in another language',
                                            'friendly and warm', 'follow the instructions')
  end

  it 'adds the web tools and their rules only when the agent may search' do
    toolbox = Crm::AiTools::Toolbox.new(agent: agent)
    expect(request_for(toolbox)[:tools].map(&:name)).not_to include('web_search')

    create(:crm_ai_web_search_key, account: account, provider: 'firecrawl')
    toolbox = Crm::AiTools::Toolbox.new(agent: agent)
    request = request_for(toolbox)

    expect(request[:tools].map(&:name)).to include('web_search', 'read_web_page')
    expect(request[:system]).to include('## Web search', 'cite the source')
    expect(request[:system]).not_to include('Tools of other systems')
  end
end
