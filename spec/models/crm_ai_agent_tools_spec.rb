require 'rails_helper'

RSpec.describe CrmAiAgentTools do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let!(:tool) { create(:crm_ai_tool, account: account) }
  let!(:other) { create(:crm_ai_tool, account: account) }

  def agent_with(choices)
    build(:crm_ai_agent, account: account, tool_choices: choices)
  end

  def errors_of(choices)
    agent = agent_with(choices)
    agent.valid?
    agent.errors[:tool_choices]
  end

  it 'keeps one choice per tool of the account, sorted, read by default' do
    agent = agent_with([{ tool_id: other.id.to_s, mode: 'action' }, { 'tool_id' => tool.id }, { tool_id: other.id, mode: 'read' },
                        { tool_id: 'x' }, {}])

    agent.valid?
    expect(agent.errors[:tool_choices]).to be_empty
    expect(agent.tool_choices).to eq([{ 'tool_id' => tool.id, 'mode' => 'read' }, { 'tool_id' => other.id, 'mode' => 'action' }])
  end

  it 'refuses tools of another account, unknown modes and too many tools' do
    expect(errors_of([{ tool_id: create(:crm_ai_tool).id }])).to include(CrmAiAgent.error_text(:tool_invalid))
    expect(errors_of([{ tool_id: tool.id, mode: 'write' }])).to include(CrmAiAgent.error_text(:tool_mode_invalid))
    stub_const('CrmAiAgentTools::MAX_TOOLS', 1)
    expect(errors_of([{ tool_id: tool.id }, { tool_id: other.id }])).to include(CrmAiAgent.error_text(:tools_too_many))
  end

  it 'reads only the choices whose tool still exists' do
    choices = [{ 'tool_id' => tool.id, 'mode' => 'action' }, { 'tool_id' => 0, 'mode' => 'read' }]

    expect(CrmAiAgent.existing_tool_choices(account.id, choices)).to eq([{ 'tool_id' => tool.id, 'mode' => 'action' }])
    expect(CrmAiAgent.existing_tool_choices(create(:account).id, choices)).to eq([])
  end

  it 'says whether something chosen may change the other system, also an MCP tool chosen as read' do
    mcp = create(:crm_ai_tool, :mcp, account: account)

    expect(agent_with([]).acts_on_other_systems?).to be(false)
    expect(agent_with([{ 'tool_id' => tool.id, 'mode' => 'read' }]).acts_on_other_systems?).to be(false)
    expect(agent_with([{ 'tool_id' => tool.id, 'mode' => 'action' }]).acts_on_other_systems?).to be(true)
    expect(mcp.mcp_tools.any? { |entry| entry['read_only'] != true }).to be(true)
    expect(agent_with([{ 'tool_id' => mcp.id, 'mode' => 'read' }]).acts_on_other_systems?).to be(true)
  end
end
