require 'rails_helper'

RSpec.describe Crm::Followups::ReplyJob do
  let(:run) { create(:crm_followup_run, flow: create(:crm_followup_flow, :active)) }
  let(:message) { create(:message, conversation: run.conversation, account: run.account, message_type: :incoming) }
  let(:runner) { instance_double(Crm::Followups::Runner, handle_reply!: nil) }

  before { allow(Crm::Followups::Runner).to receive(:new).and_return(runner) }

  it 'lets the AI read the reply on the first attempt' do
    described_class.perform_now(run.id, message.id)

    expect(runner).to have_received(:handle_reply!).with(message, use_ai: true, paused: false)
  end

  it 'does not call the AI again on a retry' do
    job = described_class.new(run.id, message.id)
    job.executions = 1
    job.perform_now

    expect(runner).to have_received(:handle_reply!).with(message, use_ai: false, paused: false)
  end

  it 'still hands the reply to the run, paused, when the Follow-ups module is off' do
    run.account.disable_features!('crm_followups')

    described_class.perform_now(run.id, message.id)

    expect(runner).to have_received(:handle_reply!).with(message, use_ai: true, paused: true)
  end
end
