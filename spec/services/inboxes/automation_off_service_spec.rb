require 'rails_helper'

RSpec.describe Inboxes::AutomationOffService do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account, enable_auto_assignment: false) }
  let(:other_inbox) { create(:inbox, account: account) }
  let(:turn_off) { described_class.new(inbox: inbox).perform }

  describe 'internal AI agents' do
    let(:agent) { create(:crm_ai_agent, account: account) }

    before { [inbox, other_inbox].each { |item| agent.crm_ai_agent_inboxes.create!(inbox: item) } }

    it 'removes them from this inbox only and keeps the agent' do
      turn_off

      expect(agent.reload.crm_ai_agent_inboxes.pluck(:inbox_id)).to eq([other_inbox.id])
      expect(inbox.reload.automation_mode).to be_nil
      expect(other_inbox.reload.automation_mode).to eq('crm_ai_agents')
    end

    it 'leaves in the audit log who stopped answering' do
      agent

      expect { turn_off }.to change { account.associated_audits.where(auditable_type: 'CrmAiAgentInbox', action: 'destroy').count }.by(1)
      expect(Audited::Audit.last.audited_changes).to eq('crm_ai_agent_id' => agent.id, 'inbox_id' => inbox.id)
    end

    it 'opens the conversations they were answering, for the team' do
      waiting = create(:conversation, account: account, inbox: inbox)
      elsewhere = create(:conversation, account: account, inbox: other_inbox)
      expect([waiting, elsewhere].map(&:status)).to eq(%w[pending pending])

      perform_enqueued_jobs(only: Inboxes::ReleaseBotConversationsJob) { turn_off }

      expect(waiting.reload).to have_attributes(status: 'open', assignee_id: nil)
      expect(elsewhere.reload.status).to eq('pending')
      expect(create(:conversation, account: account, inbox: Inbox.find(inbox.id)).status).to eq('open')
    end

    it 'cancels only the AI answers still waiting in the queue' do
      conversation = create(:conversation, account: account, inbox: inbox)
      rows = %w[ai_agent followup campaign].index_with do |source|
        CrmOutboundMessage.create!(account: account, inbox: inbox, conversation: conversation, content: 'Oi', source_type: source,
                                   scheduled_at: 1.hour.from_now)
      end

      turn_off

      expect(rows.transform_values { |row| row.reload.status }).to eq('ai_agent' => 'cancelled', 'followup' => 'queued', 'campaign' => 'queued')
    end
  end

  describe 'chatbots' do
    let(:flow) do
      { 'triggers' => [{ 'type' => 'any_message' }], 'start' => 'b1', 'blocks' => [{ 'id' => 'b1', 'type' => 'message', 'text' => 'Oi' }] }
    end
    let(:chatbot) { create(:crm_chatbot, account: account, inbox: inbox, flow: flow) }

    before { chatbot.chatbot_inboxes.create!(inbox: other_inbox) }

    it 'removes them from this inbox only, keeps the chatbot and ends its conversations here' do
      conversation = create(:conversation, account: account, inbox: inbox)
      run = CrmChatbotRun.create!(account: account, chatbot: chatbot, version: chatbot.published_version, conversation: conversation)

      turn_off

      expect(chatbot.reload.chatbot_inboxes.pluck(:inbox_id)).to eq([other_inbox.id])
      expect(run.reload).to have_attributes(status: 'cancelled', end_reason: 'chatbot_left_inbox')
      expect(inbox.reload.automation_mode).to be_nil
      expect(other_inbox.reload.automation_mode).to eq('chatbot')
    end
  end

  describe 'external bot' do
    let(:agent_bot) { create(:agent_bot, account: account) }

    before { [inbox, other_inbox].each { |item| create(:agent_bot_inbox, inbox: item, agent_bot: agent_bot) } }

    it 'disconnects it here, frees its conversations and keeps it in the other inboxes' do
      conversation = create(:conversation, account: account, inbox: inbox)
      expect(conversation.reload).to have_attributes(status: 'pending', assignee_agent_bot_id: agent_bot.id)

      perform_enqueued_jobs(only: Inboxes::ReleaseBotConversationsJob) { turn_off }

      expect(inbox.reload.automation_mode).to be_nil
      expect(conversation.reload).to have_attributes(status: 'open', assignee_agent_bot_id: nil, ai_assignee_type: nil)
      expect(other_inbox.reload.automation_mode).to eq('external_bot')
      expect(AgentBot.exists?(agent_bot.id)).to be(true)
    end
  end

  describe 'Dialogflow' do
    it 'turns the hook off even when its saved settings are no longer valid' do
      hook = create(:integrations_hook, :dialogflow, account: account, inbox: inbox)
      hook.update_columns(settings: { 'project_id' => 'test' }) # rubocop:disable Rails/SkipsModelValidations

      turn_off

      expect(hook.reload).to be_disabled
      expect(inbox.reload.automation_mode).to be_nil
    end
  end
end
