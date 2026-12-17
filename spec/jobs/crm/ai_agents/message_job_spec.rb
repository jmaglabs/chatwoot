require 'rails_helper'

RSpec.describe Crm::AiAgents::MessageJob do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:channel) { create(:channel_api, account: account) }
  let(:inbox) { channel.inbox }
  let(:pilot_bot) { create(:agent_bot, account: account, outgoing_url: nil) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let!(:agent) { create(:crm_ai_agent, account: account) }

  around do |example|
    with_modified_env(CRM_TRIAGE_PILOT_INBOX_ID: inbox.id.to_s, CRM_TRIAGE_PILOT_BOT_ID: pilot_bot.id.to_s) { example.run }
  end

  before do
    create(:agent_bot_inbox, inbox: inbox, agent_bot: pilot_bot)
    allow(Crm::Ai::Client).to receive(:new).and_return(client)
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: 'Oi! Como ajudo?', usage: nil))
  end

  it 'keeps an inbox with the triage pilot bot on the bot (one mode per inbox) and ignores an old internal link' do
    expect(agent.crm_ai_agent_inboxes.build(inbox: inbox)).not_to be_valid
    agent.crm_ai_agent_inboxes.new(inbox: inbox).save!(validate: false)
    conversation = create(:conversation, account: account, inbox: inbox, status: :pending)
    message = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                               sender: conversation.contact, content: 'Preciso de ajuda')

    expect(SupportTriage::Pilot.accepts_message?(message)).to be(true)
    expect(SupportTriage::Pilot.bot_for(conversation)).to eq(pilot_bot)
    described_class.perform_now(message.id)
    expect(client).not_to have_received(:chat)
  end

  it 'answers with the AI agent once the pilot bot leaves the inbox and keeps the pilot out' do
    inbox.agent_bot_inbox.destroy!
    agent.crm_ai_agent_inboxes.create!(inbox: inbox)
    conversation = create(:conversation, account: account, inbox: inbox)
    message = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                               sender: conversation.contact, content: 'Preciso de ajuda')

    expect(SupportTriage::Pilot.accepts_message?(message)).to be(false)
    expect(SupportTriage::Pilot.bot_for(conversation)).to be_nil

    perform_enqueued_jobs(only: Crm::OutboundDeliveryJob) { described_class.perform_now(message.id) }

    expect(conversation.messages.outgoing.where(sender: agent.agent_bot).pluck(:content)).to eq(['Oi! Como ajudo?'])
    expect(SupportCase.where(conversation: conversation)).to be_empty
  end

  it 'does nothing for a deleted message' do
    expect { described_class.perform_now(0) }.not_to raise_error
    expect(client).not_to have_received(:chat)
  end
end
