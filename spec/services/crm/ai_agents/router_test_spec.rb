require 'rails_helper'

RSpec.describe Crm::AiAgents::RouterTest do
  let(:account) { create(:account) }
  let(:agent) { create(:crm_ai_agent, account: account, name: 'Financeiro') }
  let(:reserve) { create(:crm_ai_agent, account: account, name: 'Recepção') }
  let(:router) { create(:crm_ai_router, agent: agent, fallback_agent: reserve) }
  let(:client) { instance_double(Crm::Ai::Client) }

  before { allow(Crm::Ai::Client).to receive(:new).and_return(client) }

  def run(content)
    usage = build(:crm_ai_usage, account: account)
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: content, usage: usage))
    described_class.new(router, 'Cadê meu boleto?').perform
  end

  it 'says the intent, how sure it is and who would answer, and writes nothing' do
    router

    expect do
      expect(run('{"intent": 1, "confidence": 0.8}')).to include(intent: 'Financeiro', confidence: 80, min_confidence: 60, reason: 'chosen',
                                                                 agent_name: 'Financeiro', cost_cents: 0.12)
    end
      .not_to(change { [Message.count, CrmAiRun.count, CrmOutboundMessage.count] })
    expect(Crm::Ai::Client).to have_received(:new).with(hash_including(feature: 'test', source: router, conversation: nil))
  end

  it 'falls on the fallback agent in doubt, without a subject, with an agent off and when the call fails' do
    expect(run('{"intent": 1, "confidence": 0.2}')).to include(reason: 'low_confidence', agent_name: 'Recepção')
    expect(run('{"intent": 0, "confidence": 1}')).to include(reason: 'no_intent', intent: nil, agent_name: 'Recepção')
    expect(run('nada')).to include(reason: 'failed', error: 'invalid_answer', agent_name: 'Recepção')
    agent.update!(enabled: false)
    expect(run('{"intent": 1, "confidence": 1}')).to include(reason: 'agent_off', agent_name: 'Recepção')
  end
end
