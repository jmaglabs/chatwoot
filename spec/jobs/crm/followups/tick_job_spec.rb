require 'rails_helper'

RSpec.describe Crm::Followups::TickJob do
  it 'queues the runs whose wait is over' do
    flow = create(:crm_followup_flow, :active)
    due = create(:crm_followup_run, flow: flow, status: :waiting, wake_at: 1.minute.ago)
    create(:crm_followup_run, flow: flow, status: :waiting, wake_at: 1.hour.from_now)
    create(:crm_followup_run, flow: flow, status: :completed, wake_at: 1.hour.ago)

    described_class.perform_now

    expect(Crm::Followups::AdvanceJob).to have_been_enqueued.exactly(:once)
    expect(Crm::Followups::AdvanceJob).to have_been_enqueued.with(due.id)
  end
end
