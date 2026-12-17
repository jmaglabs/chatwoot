require 'rails_helper'

# Jobs and services stop early for an account whose module is off, and leave
# the data as it is, so turning the module back on picks up where it was.
RSpec.describe AccountModules do
  describe 'when a module is off in jobs and services' do
    include ActiveJob::TestHelper

    let(:account) { create(:account) }
    let(:inbox) { create(:inbox, account: account) }
    let(:conversation) { create(:conversation, account: account, inbox: inbox) }

    def turn_off(*names)
      account.disable_features!(*names)
      account.reload
    end

    describe 'Follow-ups' do
      let(:flow) { create(:crm_followup_flow, :active, account: account) }
      let!(:run) { create(:crm_followup_run, flow: flow, conversation: conversation, status: :waiting, wake_at: 1.minute.ago) }

      it 'does not wake or advance runs while the module is off, and resumes them once it is on' do
        turn_off('crm_followups')

        Crm::Followups::TickJob.perform_now
        expect(Crm::Followups::AdvanceJob).not_to have_been_enqueued

        allow(Crm::Followups::Runner).to receive(:new).and_call_original
        Crm::Followups::AdvanceJob.perform_now(run.id)
        expect(Crm::Followups::Runner).not_to have_received(:new)
        expect(run.reload).to have_attributes(status: 'waiting')

        account.enable_features!('crm_followups')
        Crm::Followups::TickJob.perform_now
        expect(Crm::Followups::AdvanceJob).to have_been_enqueued.with(run.id)
      end

      it 'still stops a stop-on-reply run when the customer answers while the module is off' do
        allow(Crm::Outbound).to receive(:cancel)
        message = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'Oi')
        turn_off('crm_followups')

        Crm::Followups::ReplyJob.perform_now(run.id, message.id)

        expect(run.reload).to have_attributes(status: 'cancelled', end_reason: 'customer_replied')
        expect(Crm::Outbound).to have_received(:cancel).with(source_type: 'followup', source_id: run.id)
        account.enable_features!('crm_followups')
        Crm::Followups::TickJob.perform_now
        expect(Crm::Followups::AdvanceJob).not_to have_been_enqueued
      end

      it 'does not start silence flows while the module is off' do
        flow.update!(trigger_type: 'silence', trigger_config: { 'silence_hours' => 24 }, activated_at: 3.days.ago)
        allow(Crm::Followups::SilenceFinder).to receive(:new).and_call_original
        turn_off('crm_followups')

        Crm::Followups::SilenceScanJob.perform_now

        expect(Crm::Followups::SilenceFinder).not_to have_received(:new)
      end
    end

    describe 'Crm::Outbound delivery' do
      it 'skips a queued follow-up bubble with module_disabled and still sends a campaign one' do
        followup_row = create(:crm_outbound_message, conversation: conversation, source_type: 'followup')
        campaign = create(:crm_campaign, account: account, status: 'running')
        campaign_row = create(:crm_outbound_message, conversation: conversation, source_type: 'campaign', source_id: campaign.id)
        turn_off('crm_followups')

        Crm::OutboundDeliveryJob.perform_now(followup_row.id)
        Crm::OutboundDeliveryJob.perform_now(campaign_row.id)

        expect(followup_row.reload).to have_attributes(status: 'skipped', error_code: 'module_disabled', message_id: nil)
        expect(campaign_row.reload).to have_attributes(status: 'sent')
      end
    end

    describe 'AI agents' do
      let!(:agent) do
        create(:crm_ai_agent, account: account, capabilities: %w[handoff move_card open_case schedule_followup]).tap do |item|
          item.crm_ai_agent_inboxes.create!(inbox: inbox)
        end
      end

      it 'does not answer, call the AI or hold new conversations while the module is off' do
        message = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                                   sender: conversation.contact, content: 'Olá')
        allow(Crm::Ai::Client).to receive(:new).and_call_original
        expect(inbox.active_bot?).to be(true)
        turn_off('ai_agents')

        expect { Crm::AiAgents::Responder.new(message).perform }.not_to change(CrmOutboundMessage, :count)
        expect(Crm::Ai::Client).not_to have_received(:new)
        create(:crm_ai_setting, :active, account: account)
        expect(Crm::Ai::Client.new(account: account, feature: 'agent').blocked_reason).to eq(:disabled)
        expect(inbox.reload.active_bot?).to be(false)
        expect(agent.reload).to be_present
      end

      it 'leaves out the tools of modules that are off' do
        turn_off('crm_funnels', 'support_cases')

        actions = Crm::AiAgents::Actions.new(agent: agent, conversation: conversation)

        expect(actions.tool_names).not_to include('move_card', 'open_case')
        expect(actions.tool_names).not_to be_empty
      end
    end

    describe 'Ads' do
      it 'does not track ad clicks while the module is off' do
        message = create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :incoming,
                                   content_attributes: { referral: { source_type: 'ad', source_id: '120000001' } })
        turn_off('crm_ads')

        expect { Crm::Ads::Tracker.new(message.reload).perform }.not_to change(CrmAd, :count)
      end
    end

    describe 'Leads' do
      it 'does not mark leads by rule while the module is off' do
        label = create(:label, account: account)
        create(:crm_lead_rule, account: account, condition_type: 'label', label: label)
        turn_off('crm_leads')

        expect do
          Crm::Leads::RuleEngine.new(conversation.contact).labels_added([label.title], conversation: conversation)
        end.not_to change(CrmLeadMark, :count)
      end
    end

    describe 'Conversation PDF export' do
      it 'fails a pending export without generating it while the module is off' do
        user = create(:user, account: account)
        export = conversation.exports.create!(account: account, user: user, options: { 'time_zone' => 'UTC', 'locale' => 'en' })
        turn_off('conversation_pdf_export')

        ConversationExports::GenerateJob.perform_now(export.id)

        expect(export.reload).to have_attributes(status: 'failed', error_message: 'module_disabled')
        expect(export.file).not_to be_attached
      end
    end
  end
end
