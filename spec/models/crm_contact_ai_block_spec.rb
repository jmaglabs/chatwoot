require 'rails_helper'

RSpec.describe CrmContactAiBlock do
  let(:account) { create(:account) }
  let(:ai_inbox) { create(:inbox, account: account) }
  let(:contact) { create(:contact, account: account) }
  let(:user) { create(:user, account: account) }

  before { create(:crm_ai_agent, account: account).crm_ai_agent_inboxes.create!(inbox: ai_inbox) }

  it 'blocks once, tells who did it and unblocks', :aggregate_failures do
    block = described_class.block!(contact, created_by: user)
    expect(block).to be_previously_new_record
    expect(block.created_by).to eq(user)
    expect(described_class.block!(contact)).not_to be_previously_new_record
    expect(described_class.blocked?(contact)).to be(true)
    expect(described_class.blocked?(contact.id)).to be(true)
    expect(described_class.blocked?(nil)).to be(false)

    expect(described_class.unblock!(contact)).to be(true)
    expect(described_class.unblock!(contact)).to be(false)
    expect(described_class.blocked?(contact)).to be(false)
  end

  it 'refuses a contact of another account' do
    other = create(:contact, account: create(:account))

    expect(described_class.new(account: account, contact: other)).not_to be_valid
  end

  it 'tells the account webhooks and the screens that the contact changed', :aggregate_failures do
    allow(Rails.configuration.dispatcher).to receive(:dispatch)

    described_class.block!(contact)
    described_class.block!(contact)
    described_class.unblock!(contact)

    expect(Rails.configuration.dispatcher).to have_received(:dispatch)
      .with(Events::Types::CONTACT_UPDATED, anything, contact: contact, changed_attributes: { 'ai_blocked' => [false, true] }).once
    expect(Rails.configuration.dispatcher).to have_received(:dispatch)
      .with(Events::Types::CONTACT_UPDATED, anything, contact: contact, changed_attributes: { 'ai_blocked' => [true, false] }).once
  end

  describe 'conversations waiting for the AI' do
    let(:chatbot_inbox) { create(:inbox, account: account) }

    it 'opens them for the team, without a handoff, when only the AI answers there', :aggregate_failures do
      waiting = create(:conversation, account: account, inbox: ai_inbox, contact: contact)
      expect(waiting).to be_pending
      taken = create(:conversation, account: account, inbox: ai_inbox, contact: contact, status: :pending, assignee: user)
      flow = { 'triggers' => [{ 'type' => 'any_message' }], 'start' => 'b1', 'blocks' => [{ 'id' => 'b1', 'type' => 'message', 'text' => 'Oi!' }] }
      create(:crm_chatbot, account: account, inbox: chatbot_inbox, flow: flow)
      with_chatbot = create(:conversation, account: account, inbox: chatbot_inbox, contact: contact)

      described_class.block!(contact)

      expect(waiting.reload).to be_open
      expect(waiting.waiting_since).to be_present
      expect(taken.reload).to be_pending
      expect(with_chatbot.reload).to be_pending
      expect(CrmAiHandoff.where(conversation_id: [waiting.id, taken.id, with_chatbot.id])).to be_empty
    end
  end
end
