require 'rails_helper'

# While the AI suspects spam or another robot, nothing automatic goes to the contact, whatever starts it and
# whenever it started. The clock moves here: with a stopped clock the follow-ups end for another reason.
RSpec.describe 'Automatic messages to who the AI suspects' do # rubocop:disable RSpec/DescribeClass
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:inbox) { create(:channel_api, account: account).inbox }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :open, assignee: nil) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:steps) { [{ 'id' => 'say', 'type' => 'send_message', 'content' => 'Oi, posso ajudar?' }, { 'id' => 'done', 'type' => 'end' }] }
  let(:flow) { create(:crm_followup_flow, :active, account: account, steps: steps) }
  let(:handoff) { create(:crm_ai_handoff, account: account, conversation: conversation, reason: 'possible_bot') }

  def sent
    conversation.messages.where(private: false, message_type: %i[outgoing template])
  end

  def contact_writes
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, sender: conversation.contact)
  end

  def suspect!
    contact_writes
    travel 5.seconds
    handoff
    travel 5.seconds
  end

  def start(reason)
    perform_enqueued_jobs(except: WebhookJob) { Crm::Followups::Starter.start(flow: flow, conversation: conversation, reason: reason) }
    CrmFollowupRun.last
  end

  describe 'a follow-up that starts after the suspicion' do
    before { suspect! }

    (Crm::Followups::Starter::REASONS - %w[manual]).each do |reason|
      it "sends nothing when it starts by itself (#{reason})", :aggregate_failures do
        expect(start(reason)).to have_attributes(status: 'cancelled', end_reason: 'unwanted_contact')
        expect(sent).to be_empty
      end
    end

    it 'goes on when a person starts it' do
      expect(start('manual').reload).not_to be_cancelled
      expect(sent.pluck(:content)).to eq(['Oi, posso ajudar?'])
    end

    it 'sends nothing when the contact writes again and the funnel moves the card', :aggregate_failures do
      funnel = create(:crm_funnel, :with_stages, account: account)
      first, second = funnel.stages.order(:position).first(2)
      create(:crm_task, funnel: funnel, stage: first, account: account, conversation: conversation, contact: conversation.contact)
      funnel.update!(event_routes: { 'customer_replied' => second.id })
      flow.update!(trigger_type: 'stage_entered', trigger_config: { 'funnel_id' => funnel.id, 'stage_id' => second.id })
      travel 5.seconds

      perform_enqueued_jobs(except: WebhookJob) { contact_writes }

      expect(CrmTask.find_by(conversation: conversation).stage).to eq(second)
      expect(CrmFollowupRun.last).to have_attributes(start_reason: 'stage_entered', status: 'cancelled', end_reason: 'unwanted_contact')
      expect(sent).to be_empty
    end
  end

  it 'does not deliver a follow-up message that was already in the queue', :aggregate_failures do
    create(:crm_send_guard, inbox: inbox, random_delay_min_seconds: 120, random_delay_max_seconds: 120)
    run = create(:crm_followup_run, flow: flow, conversation: conversation, start_reason: 'stage_entered')
    Crm::Followups::Runner.new(run).advance!
    row = CrmOutboundMessage.find_by!(source_type: 'followup', source_id: run.id)
    suspect!
    travel 130.seconds

    Crm::OutboundDeliveryJob.perform_now(row.id)

    expect(row.reload.error_code).to eq('unwanted_contact')
    expect(sent).to be_empty
  end

  describe 'marketing' do
    it 'stops the campaign and the follow-ups it starts, and nothing a person sends', :aggregate_failures do
      suspect!

      expect(Crm::SendStop.blocked_reason(conversation, marketing: true)).to eq('unwanted_contact')
      expect(Crm::SendStop.blocked_reason(conversation)).to be_nil
    end

    it 'skips a campaign message that was already in the queue' do
      campaign = create(:crm_campaign, account: account, status: 'running')
      row = Crm::Outbound.enqueue(conversation: conversation, content: 'Oferta!', source_type: 'campaign', source_id: campaign.id).first
      suspect!

      Crm::OutboundDeliveryJob.perform_now(row.id)

      expect(row.reload).to have_attributes(status: 'skipped', error_code: 'unwanted_contact')
    end
  end

  it 'keeps the messages of an automation away, and only them', :aggregate_failures do
    rule = create(:automation_rule, account: account, actions: [{ action_name: 'send_message', action_params: ['Olá!'] },
                                                                { action_name: 'add_label', action_params: ['suspeito'] }])
    suspect!

    AutomationRules::ActionService.new(rule, account, conversation).perform
    expect(conversation.reload.label_list).to eq(['suspeito'])
    expect(sent).to be_empty

    handoff.acknowledge!(admin)
    AutomationRules::ActionService.new(rule, account, conversation).perform
    expect(sent.count).to eq(1)
  end

  it 'does not send the message of the automatic closing' do
    account.update!(auto_resolve_message: 'Encerrada por falta de resposta')
    suspect!

    expect { MessageTemplates::Template::AutoResolve.new(conversation: conversation).perform }.not_to change(Message, :count)
  end

  describe 'the satisfaction survey' do
    before { inbox.update!(csat_survey_enabled: true) }

    def survey
      conversation.update!(status: :resolved)
      Crm::AiAgents::BackOnResolve.resolved(conversation)
      CsatSurveyService.new(conversation: conversation).perform
      sent.where(content_type: 'input_csat')
    end

    it 'does not go to who was only closed' do
      suspect!
      expect(survey).to be_empty
      expect(handoff.reload).to have_attributes(status: 'released', released_by_id: nil)
    end

    it 'goes when a person attended the alert' do
      suspect!
      handoff.acknowledge!(admin)
      expect(survey.count).to eq(1)
    end
  end

  describe 'CrmAiHandoff.unwanted?' do
    before { suspect! }

    it 'ends when a person gives the conversation back to the AI' do
      expect { handoff.release!(admin) }.to change { CrmAiHandoff.unwanted?(conversation) }.from(true).to(false)
    end

    it 'ends when the contact writes again after it was only closed', :aggregate_failures do
      handoff.release!
      expect(CrmAiHandoff.unwanted?(conversation)).to be(true)
      travel 1.minute
      contact_writes
      expect(CrmAiHandoff.unwanted?(conversation)).to be(false)
    end

    it 'does not mind any other handoff, nor other conversations', :aggregate_failures do
      expect(CrmAiHandoff.unwanted?(create(:conversation, account: account))).to be(false)
      other = create(:crm_ai_handoff, account: account, reason: 'customer_asked')
      expect(CrmAiHandoff.unwanted?(other.conversation)).to be(false)
    end
  end
end
