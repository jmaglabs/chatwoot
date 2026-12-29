require 'rails_helper'

# Seen in Atendimento: what the AI never took is in "Fila", not in "Com a IA".
RSpec.describe Crm::AiAgents::MissedMessages do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:inbox) { create(:inbox, account: account) }
  let(:ai_agent) { create(:crm_ai_agent, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: nil, status: :pending) }

  before do
    create(:crm_ai_setting, :active, :with_api_key, account: account)
    ai_agent.crm_ai_agent_inboxes.create!(inbox: inbox)
    customer_writes
  end

  def customer_writes
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, created_at: 30.minutes.ago)
    conversation.update!(waiting_since: 30.minutes.ago)
  end

  def tabs
    attendance = Crm::Attendance.new(account: account, user: admin, administrator: true)
    Crm::Attendance::TABS.select { |tab| attendance.conversations(tab).exists?(id: conversation.id) }
  end

  def run_at(time)
    CrmAiRun.create!(account: account, conversation: conversation, crm_ai_agent: ai_agent, kind: 'message', source_id: 1,
                     outcome: 'not_used', created_at: time)
  end

  [false, true].each do |rule|
    context "with new_conversations_pending #{rule}" do
      before { account.update!(new_conversations_pending: rule) }

      it 'waits in the queue only, open or pending' do
        expect(tabs).to eq(['queue'])
        conversation.update!(status: :open)
        expect(tabs).to eq(['queue'])
      end

      it 'does not count what the AI did before this wait' do
        run_at(1.hour.ago)
        expect(tabs).to eq(['queue'])
      end

      it 'is with the AI once it takes the message, also to answer at the next opening' do
        run_at(29.minutes.ago)
        expect(tabs).to eq(['automatic'])
      end

      it 'leaves alone who never wrote: empty, or only with what we sent' do
        conversation.messages.destroy_all
        expect(tabs).to eq(['automatic'])
        create(:message, :bot_message, account: account, inbox: inbox, conversation: conversation)
        conversation.update!(waiting_since: 30.minutes.ago)
        expect(tabs).to eq(['automatic'])
      end

      it 'gives the AI a moment to start, and keeps with it who is not waiting' do
        conversation.update!(waiting_since: 1.minute.ago)
        expect(tabs).to eq(['automatic'])
        conversation.update!(waiting_since: nil)
        expect(tabs).to eq(['automatic'])
      end

      it 'stays with the AI when a person gave it back meanwhile' do
        create(:crm_ai_handoff, account: account, conversation: conversation, crm_ai_agent: ai_agent, reason: 'manual').release!(admin)
        expect(tabs).to eq(['automatic'])
      end

      it 'does not touch an inbox where another bot answers' do
        build(:agent_bot_inbox, inbox: inbox, agent_bot: create(:agent_bot, account: account)).save!(validate: false)
        expect(tabs).to eq(['automatic'])
      end
    end
  end
end
