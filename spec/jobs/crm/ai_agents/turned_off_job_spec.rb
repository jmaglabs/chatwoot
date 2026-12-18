# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Crm::AiAgents::TurnedOffJob do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: nil, status: :pending) }
  let(:agent) { create(:crm_ai_agent, account: account) }
  let(:message) { create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'Oi') }
  let!(:waiting) do
    CrmAiAgentInbox.create!(crm_ai_agent: agent, inbox: inbox)
    CrmOutboundMessage.create!(account: account, inbox: inbox, conversation: conversation, content: 'Olá', scheduled_at: 1.minute.from_now,
                               source_type: 'ai_agent', source_id: message.id, sender: agent.agent_bot)
  end

  it 'runs when the agent is turned off, and only then' do
    expect { agent.update!(enabled: false) }.to have_enqueued_job(described_class).with(agent)
    expect { agent.update!(enabled: true) }.not_to have_enqueued_job(described_class)
  end

  it 'drops the answers in the queue, asks another agent and gives the conversations to the team' do
    agent.update!(enabled: false)

    clear_enqueued_jobs
    described_class.perform_now(agent)
    expect(Crm::AiAgents::MessageJob).to have_been_enqueued.with(message.id)
    expect(Inboxes::ReleaseBotConversationsJob).to have_been_enqueued.with(inbox.id)
    expect(waiting.reload).to be_cancelled

    Inboxes::ReleaseBotConversationsJob.perform_now(inbox.id)
    expect(conversation.reload).to be_open
  end

  it 'leaves the conversations waiting when another agent answers there' do
    CrmAiAgentInbox.create!(crm_ai_agent: create(:crm_ai_agent, account: account), inbox: inbox)
    agent.update!(enabled: false)

    expect { described_class.perform_now(agent) }.not_to have_enqueued_job(Inboxes::ReleaseBotConversationsJob)
    Inboxes::ReleaseBotConversationsJob.perform_now(inbox.id)
    expect(conversation.reload).to be_pending
  end

  it 'does nothing when the agent is on again' do
    described_class.perform_now(agent)
    expect(waiting.reload).to be_queued
  end
end
