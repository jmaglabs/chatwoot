require 'rails_helper'

RSpec.describe Crm::AiAgents::Consultation do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let!(:finance) { create(:crm_ai_agent, account: account, name: 'Financeiro', instructions: 'Boleto vence dia 10.') }
  let(:agent) { create(:crm_ai_agent, account: account, name: 'Luna', consult_agent_ids: [finance.id]) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:consultation) { described_class.new(account: account, conversation: conversation) }
  let(:answered) { Crm::Ai::Result.success(content: 'Dia 10.', tool_calls: [], usage: nil) }

  before do
    allow(Crm::Ai::Client).to receive(:new).and_return(client)
    allow(client).to receive(:chat).and_return(answered)
  end

  def ask(question: 'Quando vence o boleto?', id: finance.id)
    consultation.tool_for(agent).execute(agent_id: id.to_s, question: question)
  end

  it 'asks the colleague with its own instructions, no tools and nothing of the customer, and counts it apart', :aggregate_failures do
    conversation.contact.update!(name: 'Maria Cliente')
    create(:message, account: account, conversation: conversation, message_type: :incoming, content: 'segredo do cliente')

    expect(ask).to include(status: 'answered', colleague: 'Financeiro', answer: 'Dia 10.')

    expect(Crm::Ai::Client).to have_received(:new).with(account: account, feature: 'agent_consult', source: finance,
                                                        conversation: conversation, agent: finance)
    expect(client).to have_received(:chat) do |arguments|
      expect(arguments.keys).to contain_exactly(:prompt, :system, :temperature, :max_tokens)
      expect(arguments[:prompt]).to eq('Quando vence o boleto?')
      expect(arguments[:system]).to include('Boleto vence dia 10.', 'Luna')
      expect(arguments[:system]).not_to include('segredo do cliente', 'Maria Cliente')
    end
    expect(conversation.messages.where(private: true)).to be_empty
  end

  it 'asks only once, also through another agent of the same answer', :aggregate_failures do
    tool = consultation.tool_for(agent)
    tool.execute(agent_id: finance.id, question: 'Um?')

    expect(tool.execute(agent_id: finance.id, question: 'Dois?')).to include(error: 'already_asked')
    expect(consultation.tool_for(agent)).to be_nil
    expect(client).to have_received(:chat).once
  end

  it 'asks only the colleagues the agent was given, that are on', :aggregate_failures do
    outsider = create(:crm_ai_agent, account: account)
    off = create(:crm_ai_agent, account: account, enabled: false)
    agent.update!(consult_agent_ids: [finance.id, off.id])

    expect(consultation.tool_for(agent).colleagues).to eq([finance])
    expect(ask(id: outsider.id)).to include(error: 'unknown_colleague')
    expect(ask(question: ' ')).to include(error: 'missing_question')
    expect(client).not_to have_received(:chat)
    agent.update!(consult_agent_ids: [])
    expect(consultation.tool_for(agent)).to be_nil
  end

  it 'goes on without the colleague when the provider fails or the call breaks', :aggregate_failures do
    allow(client).to receive(:chat).and_raise(ArgumentError)

    expect(ask).to include(error: 'colleague_unavailable')
    expect(consultation.entries.sole.to_h).to include(agent_id: finance.id, answer: nil, error: 'internal_error')
  end

  it 'starts turned off' do
    expect(create(:crm_ai_agent, account: account).consult_agent_ids).to eq([])
  end

  describe 'the list of colleagues' do
    it 'takes only other agents of the account and forgets a removed one', :aggregate_failures do
      outsider = create(:crm_ai_agent)
      agent.consult_agent_ids = [agent.id]
      expect(agent).not_to be_valid
      agent.consult_agent_ids = [outsider.id]
      expect(agent).not_to be_valid
      agent.reload

      finance.destroy!
      expect(agent.reload.consult_agent_ids).to eq([])
    end
  end
end
