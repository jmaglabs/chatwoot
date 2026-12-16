require 'rails_helper'

RSpec.describe Crm::AiAgents::MessageJob do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:channel) { create(:channel_api, account: account) }
  let(:inbox) { channel.inbox }
  let(:pilot_bot) { create(:agent_bot, account: account, outgoing_url: nil) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let!(:agent) do
    create(:crm_ai_agent, account: account).tap { |item| item.crm_ai_agent_inboxes.create!(inbox: inbox) }
  end

  around do |example|
    with_modified_env(CRM_TRIAGE_PILOT_INBOX_ID: inbox.id.to_s, CRM_TRIAGE_PILOT_BOT_ID: pilot_bot.id.to_s) { example.run }
  end

  before do
    create(:agent_bot_inbox, inbox: inbox, agent_bot: pilot_bot)
    allow(Crm::Ai::Client).to receive(:new).and_return(client)
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: 'Oi! Como ajudo?', usage: nil))
  end

  it 'answers with the AI agent and keeps the triage pilot out of the inbox' do
    conversation = create(:conversation, account: account, inbox: inbox)
    message = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                               sender: conversation.contact, content: 'Preciso de ajuda')

    expect(SupportTriage::Pilot.accepts_message?(message)).to be(false)
    expect(SupportTriage::Pilot.bot_for(conversation)).to be_nil
    expect(SupportTriage::MessageJob).not_to have_been_enqueued

    perform_enqueued_jobs(only: Crm::OutboundDeliveryJob) { described_class.perform_now(message.id) }

    expect(conversation.messages.outgoing.where(sender: agent.agent_bot).pluck(:content)).to eq(['Oi! Como ajudo?'])
    expect(SupportCase.where(conversation: conversation)).to be_empty
  end

  it 'lets the pilot work again when the AI agent leaves the inbox' do
    agent.crm_ai_agent_inboxes.destroy_all
    conversation = create(:conversation, account: account, inbox: inbox, status: :pending)
    message = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                               sender: conversation.contact, content: 'Preciso de ajuda')

    expect(SupportTriage::Pilot.accepts_message?(message)).to be(true)
    expect(SupportTriage::Pilot.bot_for(conversation)).to eq(pilot_bot)
  end

  it 'does nothing for a deleted message' do
    expect { described_class.perform_now(0) }.not_to raise_error
    expect(client).not_to have_received(:chat)
  end
end
