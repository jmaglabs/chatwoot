require 'rails_helper'

RSpec.describe Crm::Campaigns::Processor do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
  let(:flow) { create(:crm_followup_flow, :active, account: account) }

  def card(contact: create(:contact, account: account, name: 'Maria Teste'))
    conversation = create(:conversation, account: account, contact: contact)
    create(:crm_task, funnel: funnel, account: account, conversation: conversation, contact: contact)
  end

  def start(campaign)
    Crm::Campaigns::Launcher.new(campaign, user: admin).start!
    campaign.reload
  end

  def message_campaign(content: 'Oi {{contact.first_name}}, temos novidades!')
    start(create(:crm_campaign, account: account, content: content, audience: { funnel_id: funnel.id }))
  end

  def flow_campaign
    start(create(:crm_campaign, :flow, account: account, followup_flow: flow, audience: { funnel_id: funnel.id }))
  end

  describe 'message campaigns' do
    it 'queues the message with the variables filled through the outbound queue and finishes' do
      task = card
      campaign = message_campaign

      expect { expect(described_class.new(campaign).process_batch).to be(false) }
        .to have_enqueued_job(Crm::OutboundDeliveryJob).exactly(:once)

      message = CrmOutboundMessage.last
      expect(message).to have_attributes(source_type: 'campaign', source_id: campaign.id, conversation_id: task.conversation_id,
                                         content: 'Oi Maria, temos novidades!', status: 'queued')
      expect(campaign.recipients.first).to have_attributes(status: 'queued', error_code: nil)
      expect(campaign.reload).to have_attributes(status: 'finished', finished_at: be_present)
    end

    it 'skips opted-out contacts with the reason' do
      task = card
      create(:crm_contact_opt_out, contact: task.contact)
      campaign = message_campaign

      described_class.new(campaign).process_batch

      expect(campaign.recipients.first).to have_attributes(status: 'skipped', error_code: 'contact_opted_out')
      expect(CrmOutboundMessage.last).to have_attributes(status: 'skipped', error_code: 'contact_opted_out')
      expect(Crm::OutboundDeliveryJob).not_to have_been_enqueued
    end

    it 'skips who asked on WhatsApp to stop marketing' do
      task = card
      create(:whatsapp_marketing_preference, contact: task.contact)
      campaign = message_campaign

      described_class.new(campaign).process_batch

      expect(campaign.recipients.first).to have_attributes(status: 'skipped', error_code: 'marketing_opted_out')
      expect(Crm::OutboundDeliveryJob).not_to have_been_enqueued
    end

    it 'skips a message that renders blank' do
      card
      campaign = message_campaign(content: '{{agent.name}}')

      described_class.new(campaign).process_batch

      expect(campaign.recipients.first).to have_attributes(status: 'skipped', error_code: 'content_blank')
      expect(CrmOutboundMessage.count).to eq(0)
    end

    it 'reaches a contact with two cards once' do
      contact = create(:contact, account: account, name: 'Maria Teste')
      card(contact: contact)
      card(contact: contact)
      campaign = message_campaign

      described_class.new(campaign).process_batch

      expect(campaign.recipients_count).to eq(1)
      expect(CrmOutboundMessage.where(source_type: 'campaign').count).to eq(1)
    end

    it 'goes in batches and reports what is left' do
      3.times { card }
      campaign = message_campaign

      expect(described_class.new(campaign).process_batch(limit: 2)).to be(true)
      expect(campaign.recipients.pending.count).to eq(1)
      expect(campaign.reload).to be_running

      expect(described_class.new(campaign).process_batch(limit: 2)).to be(false)
      expect(campaign.reload).to be_finished
    end

    it 'marks a recipient failed when sending raises and goes on' do
      2.times { card }
      campaign = message_campaign
      calls = 0
      allow(Crm::Outbound).to receive(:enqueue).and_wrap_original do |original, **args|
        calls += 1
        raise 'boom' if calls == 1

        original.call(**args)
      end

      described_class.new(campaign).process_batch

      expect(campaign.recipients.order(:id).pluck(:status, :error_code)).to eq([%w[failed error], ['queued', nil]])
      expect(campaign.reload).to be_finished
    end

    it 'does nothing for a campaign that is not running' do
      card
      campaign = message_campaign
      campaign.update_columns(status: 'cancelled') # rubocop:disable Rails/SkipsModelValidations

      expect(described_class.new(campaign).process_batch).to be(false)
      expect(campaign.recipients.first).to be_pending
      expect(CrmOutboundMessage.count).to eq(0)
    end

    it 'cancels what it just queued when the campaign was cancelled meanwhile' do
      card
      campaign = message_campaign
      allow(Crm::Outbound).to receive(:enqueue).and_wrap_original do |original, **args|
        rows = original.call(**args)
        CrmCampaign.where(id: campaign.id).update_all(status: 'cancelled') # rubocop:disable Rails/SkipsModelValidations
        rows
      end

      described_class.new(campaign).process_batch

      expect(CrmOutboundMessage.last).to be_cancelled
    end

    it 'keeps what it just queued when another job finished the campaign meanwhile' do
      card
      campaign = message_campaign
      allow(Crm::Outbound).to receive(:enqueue).and_wrap_original do |original, **args|
        rows = original.call(**args)
        CrmCampaign.where(id: campaign.id).update_all(status: 'finished', finished_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
        rows
      end
      allow(Crm::Outbound).to receive(:cancel).and_call_original

      described_class.new(campaign).process_batch

      expect(Crm::Outbound).not_to have_received(:cancel)
      expect(CrmOutboundMessage.last).not_to be_cancelled
      expect(campaign.recipients.first).to be_queued
      expect(campaign.reload).to be_finished
    end
  end

  describe 'flow campaigns' do
    it 'enrolls each conversation in the flow with reason campaign' do
      task = card
      campaign = flow_campaign

      expect { described_class.new(campaign).process_batch }.to have_enqueued_job(Crm::Followups::AdvanceJob).exactly(:once)

      run = CrmFollowupRun.last
      expect(run).to have_attributes(flow: flow, conversation_id: task.conversation_id, start_reason: 'campaign', started_by: admin)
      expect(campaign.recipients.first).to have_attributes(status: 'enrolled', crm_followup_run_id: run.id)
      expect(campaign.reload).to be_finished
    end

    it 'skips a conversation where the flow is already running' do
      task = card
      create(:crm_followup_run, flow: flow, conversation: task.conversation, status: :waiting, wake_at: 1.day.from_now)
      campaign = flow_campaign

      described_class.new(campaign).process_batch

      expect(campaign.recipients.first).to have_attributes(status: 'skipped', error_code: 'already_running', crm_followup_run_id: nil)
      expect(flow.runs.count).to eq(1)
    end

    it 'skips opted-out contacts before starting the flow' do
      task = card
      create(:crm_contact_opt_out, contact: task.contact)
      campaign = flow_campaign

      described_class.new(campaign).process_batch

      expect(campaign.recipients.first).to have_attributes(status: 'skipped', error_code: 'contact_opted_out')
      expect(flow.runs.count).to eq(0)
    end

    it 'does not start the flow for who asked on WhatsApp to stop marketing' do
      task = card
      create(:whatsapp_marketing_preference, contact: task.contact)
      campaign = flow_campaign

      described_class.new(campaign).process_batch

      expect(campaign.recipients.first).to have_attributes(status: 'skipped', error_code: 'marketing_opted_out')
      expect(flow.runs.count).to eq(0)
    end

    it 'skips everyone left when the flow was turned off after the start' do
      card
      campaign = flow_campaign
      flow.update!(active: false)

      described_class.new(campaign).process_batch

      expect(campaign.recipients.first).to have_attributes(status: 'skipped', error_code: 'flow_inactive')
    end

    it 'cancels the run it just started when the campaign was cancelled meanwhile' do
      card
      campaign = flow_campaign
      allow(Crm::Followups::Starter).to receive(:start).and_wrap_original do |original, **args|
        run = original.call(**args)
        CrmCampaign.where(id: campaign.id).update_all(status: 'cancelled') # rubocop:disable Rails/SkipsModelValidations
        run
      end
      allow(Crm::Outbound).to receive(:cancel)

      described_class.new(campaign).process_batch

      expect(CrmFollowupRun.last.reload).to have_attributes(status: 'cancelled', end_reason: 'campaign_cancelled')
    end

    it 'keeps the run it just started when another job finished the campaign meanwhile' do
      card
      campaign = flow_campaign
      allow(Crm::Followups::Starter).to receive(:start).and_wrap_original do |original, **args|
        run = original.call(**args)
        CrmCampaign.where(id: campaign.id).update_all(status: 'finished', finished_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
        run
      end

      described_class.new(campaign).process_batch

      expect(CrmFollowupRun.last.reload.status).not_to eq('cancelled')
      expect(campaign.recipients.first.reload).to have_attributes(status: 'enrolled', crm_followup_run_id: CrmFollowupRun.last.id)
    end
  end

  describe Crm::Campaigns::ProcessJob do
    it 'processes a batch and enqueues itself while recipients are left' do
      stub_const('Crm::Campaigns::Processor::BATCH_SIZE', 1)
      2.times { card }
      campaign = message_campaign
      clear_enqueued_jobs

      expect { described_class.perform_now(campaign.id) }.to have_enqueued_job(described_class).with(campaign.id)
      expect(campaign.recipients.pending.count).to eq(1)
    end

    it 'ignores campaigns that are gone or not running' do
      expect { described_class.perform_now(0) }.not_to raise_error

      campaign = create(:crm_campaign, account: account, audience: { funnel_id: funnel.id })
      expect { described_class.perform_now(campaign.id) }.not_to have_enqueued_job(described_class)
    end
  end
end
