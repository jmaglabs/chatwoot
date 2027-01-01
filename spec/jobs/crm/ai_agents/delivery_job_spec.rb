require 'rails_helper'

RSpec.describe Crm::AiAgents::DeliveryJob do
  let(:account) { create(:account) }
  let(:agent) { create(:crm_ai_agent, account: account) }
  let!(:delivery) { CrmAiDelivery.hand_out!(agent, title: 'Post', request: 'Escreva um post.') }
  let(:work) { instance_double(Crm::AiAgents::Work) }

  before { allow(Crm::AiAgents::Work).to receive(:new).and_return(work) }

  def outcome(**attributes)
    allow(work).to receive(:perform).and_return(Crm::AiAgents::Work::Outcome.new(**attributes))
  end

  it 'writes the delivery once' do
    outcome(reply: 'Aqui está o post.', cost_cents: 0.5)

    2.times { described_class.perform_now(delivery.id) }

    expect(work).to have_received(:perform).once.with([{ role: 'user', content: 'Escreva um post.' }])
    expect(delivery.reload).to have_attributes(status: 'done', content: 'Aqui está o post.', cost_cents: 0.5)
    expect(delivery.finished_at).to be_present
  end

  it 'keeps why it failed and does not try again by itself' do
    outcome(reason: 'over_budget')

    described_class.perform_now(delivery.id)

    expect(delivery.reload).to have_attributes(status: 'failed', error_code: 'over_budget', content: '')
  end

  it 'does not call the AI with the module off or the agent gone' do
    account.disable_features!('ai_agents')
    allow(work).to receive(:perform)
    described_class.perform_now(delivery.id)
    expect(delivery.reload).to have_attributes(status: 'failed', error_code: 'module_off')

    account.enable_features!('ai_agents')
    delivery.update!(status: 'queued')
    agent.destroy!
    described_class.perform_now(delivery.id)

    expect(delivery.reload).to have_attributes(error_code: 'agent_gone', agent_name: agent.name)
    expect(work).not_to have_received(:perform)
  end
end
