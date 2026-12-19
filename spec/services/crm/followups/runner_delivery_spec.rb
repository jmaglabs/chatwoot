require 'rails_helper'

RSpec.describe Crm::Followups::Runner do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:inbox) { create(:channel_api, account: account).inbox }
  let(:conversation) { create(:conversation, inbox: inbox, account: account) }
  let(:steps) { [{ 'id' => 'say', 'type' => 'send_message', 'content' => 'Olá' }, { 'id' => 'done', 'type' => 'end' }] }
  let(:flow) { create(:crm_followup_flow, :active, account: account, steps: steps) }
  let(:run) { create(:crm_followup_run, flow: flow, conversation: conversation) }
  let(:row) { CrmOutboundMessage.find_by!(source_type: 'followup', source_id: run.id) }

  around { |example| freeze_time { example.run } }

  before do
    create(:crm_send_guard, inbox: inbox, random_delay_min_seconds: 120, random_delay_max_seconds: 120)
    allow(Crm::Funnels::EventRouter).to receive(:call).and_call_original
  end

  def reply
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming)
  end

  def deliver
    travel 130.seconds
    Crm::OutboundDeliveryJob.perform_now(row.id)
  end

  it 'cancels the last queued bubble on reply after the end step' do
    described_class.new(run).advance!
    expect(run.reload).to be_waiting
    travel 10.seconds
    perform_enqueued_jobs(only: [EventDispatcherJob, Crm::Followups::ReplyJob]) { reply }
    expect(run.reload).to be_cancelled
    expect { deliver }.not_to change(Message.outgoing, :count)
    expect(row.reload).to be_cancelled
    expect(Crm::Funnels::EventRouter).not_to have_received(:call).with(event: 'followup_no_reply', conversation: conversation)
  end

  it 'checks the incoming message even if its reply job is delayed' do
    described_class.new(run).advance!
    travel 10.seconds
    reply
    expect { deliver }.not_to change(Message.outgoing, :count)
    expect(row.reload.error_code).to eq('customer_replied')
  end

  it 'cancels pending delivery when disabled' do
    described_class.new(run).advance!
    flow.update!(active: false)
    expect { deliver }.not_to change(Message.outgoing, :count)
    expect(row.reload).to be_cancelled
  end

  it 'holds the queued bubble while paused, without holding the conversation, and the sweep sends it after resuming' do
    other = create(:crm_followup_run, flow: create(:crm_followup_flow, :active, account: account, steps: steps), conversation: conversation)
    described_class.new(run).advance!
    described_class.new(other).advance!
    other_row = CrmOutboundMessage.find_by!(source_type: 'followup', source_id: other.id)
    described_class.new(run).pause!

    expect { deliver }.not_to change(Message.outgoing, :count)
    expect(row.reload).to be_queued
    travel 10.minutes
    expect { Crm::OutboundDeliveryJob.perform_now(other_row.id) }.to change(Message.outgoing, :count).by(1)

    described_class.new(run).resume!
    perform_enqueued_jobs(only: Crm::OutboundDeliveryJob) { Crm::OutboundSweepJob.perform_now }
    travel 10.minutes
    Crm::OutboundDeliveryJob.perform_now(row.id) if row.reload.queued?
    expect(row.reload).to be_sent
  end

  it 'routes only after actual delivery and never requeues the last step' do
    described_class.new(run).advance!
    travel 1.minute
    described_class.new(run).advance!
    expect(Crm::Funnels::EventRouter).not_to have_received(:call)
    expect { deliver }.to change(Message.outgoing, :count).by(1)
    described_class.new(run).advance!
    expect(run.reload).to be_completed
    expect(CrmOutboundMessage.count).to eq(1)
    expect(Crm::Funnels::EventRouter).to have_received(:call).with(event: 'followup_no_reply', conversation: conversation).once
  end

  context 'when a lead enters or moves to a monitored stage' do
    let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
    let(:source) { create(:crm_lead_source, :active, account: account) }

    before do
      create(:crm_lead_rule, account: account, condition_type: 'lead_source', lead_source: source, funnel: funnel, target_inbox: inbox)
      funnel.stages.first(2).each do |stage|
        create(:crm_followup_flow, :active, account: account, steps: steps, trigger_type: 'stage_entered',
                                            trigger_config: { 'funnel_id' => funnel.id, 'stage_id' => stage.id })
      end
    end

    def receive_lead(test:)
      result = nil
      perform_enqueued_jobs(only: [EventDispatcherJob, Crm::Followups::AdvanceJob]) do
        result = Crm::LeadSources::Intake.new(source, { name: 'Ana', email: 'ana@example.com' }, remote_ip: '203.0.113.5', test: test).perform
        result.task.place!(funnel.stages.second)
      end
      result
    end

    it 'creates and moves a test card without starting any runs or sending anything' do
      result = receive_lead(test: true)
      expect(result.task.reload.stage).to eq(funnel.stages.second)
      expect(CrmFollowupRun.count).to eq(0)
      expect(CrmOutboundMessage.count).to eq(0)
    end

    it 'starts both flows for a normal lead' do
      result = receive_lead(test: false)
      expect(result.conversation).to be_present
      expect(CrmFollowupRun.count).to eq(2)
      expect(CrmOutboundMessage.queued.count).to eq(2)
    end
  end
end
