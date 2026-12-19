require 'rails_helper'

# The guide must stay true: it is compared with the prompt and the tools a real conversation gets.
RSpec.describe Mcp::AiAgents::WritingGuide do
  subject(:guide) { described_class.new(account).to_h }

  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:target) { create(:crm_ai_agent, account: account, name: 'Vendas', routing_description: 'Preços e pedidos', enabled: true) }
  let(:agent) { create(:crm_ai_agent, account: account, name: 'Luna', capabilities: CrmAiAgent::CAPABILITIES) }
  let(:request) do
    context = Struct.new(:sections).new([])
    actions = Crm::AiAgents::TestActions.new(agent: agent, inbox_ids: [inbox.id])
    Crm::AiAgents::Prompt.new(agent: agent, actions: actions, context: context, targets: [target]).request([])
  end

  it 'shows the same text the system writes around the instructions' do
    # A moment whose date and time have no "12", the id of the example agent.
    travel_to(Time.zone.parse('2027-03-04 09:05 UTC'))
    filled = guide[:prompt_the_system_builds]
             .sub('{name}', 'Luna').sub('{your instructions}', agent.instructions)
             .sub('{another agent}', 'Vendas').sub('{its routing_description}', 'Preços e pedidos').sub('12', target.id.to_s)

    real = request[:system].split(/(?=^## )/).reject { |section| section.start_with?('## Actions you can take') }.join
    expect(filled.squish).to eq(real.squish)
  end

  it 'names every section the system adds, the company memory included' do
    create(:crm_company_memory, account: account)
    titles = Crm::Ai::Context.new(conversation: create(:conversation, account: account)).sections.map { |section| section[/\A## (.+)/, 1] }

    expect(titles).to eq(['Company memory'])
    expect(guide.to_json).to include('\"Company memory\"')
  end

  it 'describes every tool the agent can get, and every capability' do
    described = guide[:agent_tools].pluck(:tool)

    expect(described).to include(*request[:tools].map { |tool| tool.is_a?(Class) ? tool.tool_name : tool.name })
    expect(guide[:agent_tools]).to all(include(description: be_present))
    expect(described_class::CAPABILITIES.keys).to match_array(CrmAiAgent::CAPABILITIES)
  end
end
