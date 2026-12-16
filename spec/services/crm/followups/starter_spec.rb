require 'rails_helper'

RSpec.describe Crm::Followups::Starter do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:conversation) { create(:conversation, account: account) }
  let(:flow) { create(:crm_followup_flow, :active, account: account) }

  it 'creates a run at the first step with a started event and queues it' do
    run = described_class.start(flow: flow, conversation: conversation, reason: 'manual', started_by: agent)

    expect(run).to have_attributes(status: 'running', cursor_step_id: 'wait_1', started_by_id: agent.id, start_reason: 'manual')
    expect(run.events.map(&:kind)).to eq(['started'])
    expect(Crm::Followups::AdvanceJob).to have_been_enqueued.with(run.id)
    expect(flow.reload.runs_count).to eq(1)
  end

  it 'never starts inactive flows, other accounts or a second active run' do
    described_class.start(flow: flow, conversation: conversation, reason: 'manual')

    expect(described_class.start(flow: flow, conversation: conversation, reason: 'manual')).to be_nil
    expect(described_class.start(flow: create(:crm_followup_flow, account: account), conversation: conversation, reason: 'manual')).to be_nil
    expect(described_class.start(flow: flow, conversation: create(:conversation), reason: 'manual')).to be_nil
    expect(CrmFollowupRun.count).to eq(1)
  end

  it 'starts again once the previous run ended' do
    first = described_class.start(flow: flow, conversation: conversation, reason: 'manual')
    first.update!(status: :completed)

    expect(described_class.start(flow: flow, conversation: conversation, reason: 'manual')).to be_present
  end
end
