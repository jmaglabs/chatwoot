require 'rails_helper'

# Calls stored before the window had its own record. Only made up data.
describe Whatsapp::ServiceWindow::SavedCalls do
  let(:now) { Time.zone.parse('2026-12-19 02:30:00') }
  let(:inbox) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox }
  let(:conversation) { create(:conversation, account: inbox.account, inbox: inbox) }
  let(:state) { Whatsapp::ServiceWindow::State.new(Conversation.find(conversation.id)) }
  let(:events) { WhatsappServiceWindowEvent.calls }

  before { travel_to(now) }

  after { GlobalConfig.clear_cache }

  def saved_call(at:, **attributes)
    travel_to(at) do
      WhatsappVoiceCall.create!(account: inbox.account, inbox: inbox, conversation: conversation, contact: conversation.contact,
                                provider_call_id: SecureRandom.hex, status: 'completed', **attributes)
    end
    WhatsappServiceWindowEvent.delete_all
    WhatsappServiceWindow.delete_all
  end

  it 'opens the window with a call of the customer that was answered, from the time of the call' do
    saved_call(at: 8.hours.ago, answered_at: 8.hours.ago)
    expect(Conversation.find(conversation.id).can_reply?).to be(false)

    described_class.new.perform

    expect(Conversation.find(conversation.id).can_reply?).to be(true)
    expect(state.expires_at).to eq(16.hours.from_now)
  end

  it 'opens with a call of the customer that nobody answered' do
    saved_call(at: 2.hours.ago, status: 'missed')
    described_class.new.perform

    expect(state).to have_attributes(status: 'open', last_activity_type: 'inbound_call_unanswered')
  end

  it 'opens with our call that the customer answered' do
    saved_call(at: 2.hours.ago, direction: 'outbound', answered_at: 2.hours.ago)
    described_class.new.perform

    expect(state).to have_attributes(status: 'open', last_activity_type: 'outbound_call_answered')
  end

  it 'stays closed with our call that the customer did not answer' do
    saved_call(at: 2.hours.ago, direction: 'outbound', status: 'missed')
    described_class.new.perform

    expect(state.status).to eq('never_opened')
  end

  it 'stays closed with a call of more than 24 hours ago' do
    saved_call(at: 25.hours.ago, answered_at: 25.hours.ago)
    described_class.new.perform

    expect(state.status).to eq('expired')
  end

  it 'uses the newest between the last message and the call' do
    saved_call(at: 5.hours.ago)
    create(:message, account: inbox.account, inbox: inbox, conversation: conversation, message_type: :incoming, created_at: 3.hours.ago)
    described_class.new.perform
    expect(state.expires_at).to eq(21.hours.from_now)

    saved_call(at: 1.hour.ago)
    described_class.new.perform
    expect(Whatsapp::ServiceWindow::State.new(Conversation.find(conversation.id)).expires_at).to eq(23.hours.from_now)
  end

  it 'respects the call events turned off by the Super Admin' do
    InstallationConfig.create!(name: Whatsapp::ServiceWindow::Settings::CONFIG_NAME, value: { 'call_events_enabled' => false })
    saved_call(at: 2.hours.ago)
    described_class.new.perform

    expect(state.status).to eq('never_opened')
  end

  it 'changes nothing the second time' do
    saved_call(at: 2.hours.ago)
    2.times { described_class.new.perform }

    expect(events.count).to eq(1)
    expect(WhatsappServiceWindow.last.last_customer_window_activity_at).to eq(2.hours.ago)
  end
end
