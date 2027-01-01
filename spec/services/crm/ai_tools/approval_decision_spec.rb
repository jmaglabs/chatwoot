require 'rails_helper'

RSpec.describe Crm::AiTools::ApprovalDecision do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:person) { create(:user, account: account, role: :administrator, name: 'Ana') }
  let(:conversation) { create(:conversation, account: account) }
  let(:cancel) { create(:crm_ai_tool, :action, account: account, name: 'Cancelar pedido') }
  let(:agent) { create(:crm_ai_agent, account: account, tool_choices: [{ tool_id: cancel.id, mode: 'action' }]) }
  let(:approval) { ask(cancel, arguments: { 'order_id' => 'A1', 'reason' => 'atraso' }) }
  let!(:stub) do
    stub_request(:post, 'https://api.example.com/orders/A1/cancel')
      .to_return(status: 200, body: '{"cpf":"11111111111"}', headers: { 'Content-Type' => 'application/json' })
  end

  before do
    allow(Resolv).to receive(:getaddresses).and_call_original
    allow(Resolv).to receive(:getaddresses).with('api.example.com').and_return(['93.184.216.34'])
  end

  def ask(tool, **values)
    CrmAiActionApproval.create!(account: account, crm_ai_agent: agent, conversation: conversation, crm_ai_tool: tool, label: tool.name, **values)
  end

  def decision(record = approval)
    described_class.new(record, user: person)
  end

  def notes
    conversation.messages.where(private: true).pluck(:content)
  end

  it 'runs the approved action once and notes the result without what the other system answered', :aggregate_failures do
    decision.approve!

    expect(stub).to have_been_requested.once
    expect(approval.reload).to have_attributes(status: 'done', http_status: 200, decided_by_id: person.id)
    expect(notes).to eq([I18n.t('crm_ai_agents.approvals.note_done', action: 'Cancelar pedido', person: 'Ana')])
    expect(notes.join).not_to include('1111')
    expect { decision(approval).approve! }.to raise_error(described_class::Refused) { |error| expect(error.code).to eq('decided') }
    expect { decision(approval).reject! }.to raise_error(described_class::Refused)
    expect(stub).to have_been_requested.once
  end

  it 'records a failure of the other system and never tries again', :aggregate_failures do
    stub_request(:post, /cancel/).to_return(status: 500, body: 'segredo')

    decision.approve!

    expect(approval.reload).to have_attributes(status: 'failed', http_status: 500)
    expect(notes.join).not_to include('segredo')
    expect { decision(approval).approve! }.to raise_error(described_class::Refused)
  end

  it 'runs nothing when a person says no', :aggregate_failures do
    decision.reject!

    expect(approval.reload).to have_attributes(status: 'refused', decided_by_id: person.id)
    expect(notes).to eq([I18n.t('crm_ai_agents.approvals.note_refused', action: 'Cancelar pedido', person: 'Ana')])
    expect(stub).not_to have_been_requested
  end

  it 'refuses what is too old', :aggregate_failures do
    approval.update!(created_at: 49.hours.ago)

    expect { decision.approve! }.to raise_error(described_class::Refused) { |error| expect(error.code).to eq('decided') }
    expect(stub).not_to have_been_requested
  end

  {
    'the tool was turned off' => ->(tool, _agent) { tool.update!(enabled: false) },
    'the tool changed after the request' => ->(tool, _agent) { tool.update!(url: 'https://api.example.com/other/{{order_id}}') },
    'the agent no longer acts with it' => ->(tool, agent) { agent.update!(tool_choices: [{ tool_id: tool.id, mode: 'read' }]) },
    'the agent no longer uses it' => ->(_tool, agent) { agent.update!(tool_choices: []) },
    'the agent was turned off' => ->(_tool, agent) { agent.update!(enabled: false) }
  }.each do |reason, change|
    it "runs nothing when #{reason}", :aggregate_failures do
      approval
      travel 1.minute
      change.call(cancel, agent)

      expect { decision(CrmAiActionApproval.find(approval.id)).approve! }
        .to raise_error(described_class::Refused) { |error| expect(error.code).to eq('unavailable') }
      expect(approval.reload.status).to eq('failed')
      expect(notes).to eq([I18n.t('crm_ai_agents.approvals.note_unavailable', action: 'Cancelar pedido', person: 'Ana')])
      expect(stub).not_to have_been_requested
    end
  end

  it 'keeps the longest name a tool of a server MCP may have' do
    name = 'a' * 128

    expect(ask(cancel, mcp_tool_name: name, arguments: {}).reload.mcp_tool_name).to eq(name)
  end

  it 'calls the tool of a server MCP' do
    mcp = create(:crm_ai_tool, :mcp, account: account, name: 'Loja')
    agent.update!(tool_choices: [{ tool_id: mcp.id, mode: 'action' }])
    allow(Resolv).to receive(:getaddresses).with('mcp.example.com').and_return(['93.184.216.40'])
    server = CrmAiMcpServer.new
    stub_request(:any, 'https://mcp.example.com/mcp').to_rack(server)
    record = ask(mcp, mcp_tool_name: 'cancel_order', arguments: { 'order_id' => 'A1' })

    decision(record).approve!

    expect(record.reload.status).to eq('done')
    expect(server.calls('tools/call').size).to eq(1)
  end
end
