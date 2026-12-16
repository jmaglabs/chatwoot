require 'rails_helper'

RSpec.describe Crm::Followups::AdvanceJob do
  it 'marks the run as failed after the retries' do
    run = create(:crm_followup_run, flow: create(:crm_followup_flow, :active))
    allow(Crm::Outbound).to receive(:cancel)

    Crm::Followups::Jobs.give_up(run.id, StandardError.new('boom'))

    expect(run.reload).to have_attributes(status: 'failed', end_reason: 'error')
  end
end
