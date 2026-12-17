require 'rails_helper'

# Payloads follow Meta's "Business-initiated calls" webhook examples (connect, statuses, terminate).
describe Whatsapp::VoiceCalls::WebhookService do
  let!(:channel) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).tap do |ch|
      ch.update!(provider_config: ch.provider_config.merge('receive_voice_calls' => true, 'make_voice_calls' => true))
    end
  end
  let(:inbox) { channel.inbox }
  let(:account) { channel.account }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:contact) { create(:contact, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact) }
  let(:call_id) { 'wacid.OUTBOUND123' }
  let(:business_number) { channel.phone_number.delete('+') }
  let!(:call) do
    WhatsappVoiceCall.create!(account: account, inbox: inbox, contact: contact, conversation: conversation, agent: agent,
                              direction: 'outbound', status: 'dialing', provider_call_id: call_id, sdp_offer: 'v=0 offer')
  end

  def webhook(value)
    { object: 'whatsapp_business_account',
      entry: [{ id: 'WABA_ID', changes: [{ field: 'calls', value: value.merge(
        messaging_product: 'whatsapp',
        metadata: { display_phone_number: business_number, phone_number_id: channel.provider_config['phone_number_id'] }
      ) }] }] }.with_indifferent_access
  end

  def call_event(event, extra = {})
    webhook(calls: [{ id: call_id, to: '5511999990000', from: business_number, event: event, direction: 'BUSINESS_INITIATED',
                      timestamp: '1671644824', biz_opaque_callback_data: "chatwoot-call-#{call.id}" }.merge(extra)])
  end

  def status_event(status, extra = {})
    webhook(statuses: [{ id: call_id, timestamp: '1671644824', type: 'call', status: status, recipient_id: '5511999990000',
                         biz_opaque_callback_data: "chatwoot-call-#{call.id}" }.merge(extra)])
  end

  def perform(payload)
    described_class.new(inbox: inbox, params: payload).perform
  end

  before { create(:inbox_member, inbox: inbox, user: agent) }

  it 'stores the SDP answer of Meta for the calling agent' do
    expect { perform(call_event('connect', session: { sdp_type: 'answer', sdp: 'v=0 answer' })) }
      .to have_enqueued_job(ActionCableBroadcastJob).with(anything, 'whatsapp_voice_call.updated', anything)

    expect(call.reload.sdp_answer).to eq('v=0 answer')
    expect(call).to be_dialing
    expect(WhatsappVoiceCall.count).to eq(1)
  end

  it 'matches a call whose Meta id was not saved yet by the callback data' do
    call.update!(provider_call_id: 'pending-abc')
    perform(call_event('connect', session: { sdp_type: 'answer', sdp: 'v=0 answer' }))

    expect(call.reload.provider_call_id).to eq(call_id)
    expect(call.sdp_answer).to eq('v=0 answer')
  end

  it 'moves to in progress when the customer picks up' do
    perform(status_event('RINGING'))
    expect(call.reload).to be_dialing
    expect(call.meta_status).to eq('RINGING')

    perform(status_event('ACCEPTED'))
    expect(call.reload).to be_in_progress
    expect(call.answered_at).to eq(Time.zone.at(1_671_644_824))
  end

  it 'records a rejected call' do
    perform(status_event('REJECTED'))
    expect(call.reload).to be_rejected
    expect(call.sdp_answer).to be_nil
    expect(call.message.reload.content).to include(agent.available_name)
  end

  it 'completes an answered call with the duration of Meta' do
    call.update!(status: 'in_progress', answered_at: Time.zone.now, sdp_answer: 'v=0 answer')
    perform(call_event('terminate', status: 'COMPLETED', start_time: '1671644824', end_time: '1671644944', duration: 120))

    call.reload
    expect(call).to be_completed
    expect(call.duration_seconds).to eq(120)
    expect(call.sdp_answer).to be_nil
  end

  it 'marks a call the customer did not answer as missed' do
    perform(call_event('terminate', status: 'COMPLETED'))
    expect(call.reload).to be_missed
    expect(call.message.reload.content).to eq(I18n.t('whatsapp_voice_calls.log_outbound.missed', agent: agent.available_name))
  end

  it 'does not create an inbound call for business-initiated events' do
    WhatsappVoiceCall.delete_all
    expect { perform(call_event('connect', id: 'wacid.unknown', biz_opaque_callback_data: nil)) }
      .not_to change(WhatsappVoiceCall, :count)
  end

  it 'ignores statuses of other calls' do
    expect { perform(status_event('ACCEPTED', id: 'wacid.other', biz_opaque_callback_data: nil)) }.not_to raise_error
    expect(call.reload).to be_dialing
  end
end
