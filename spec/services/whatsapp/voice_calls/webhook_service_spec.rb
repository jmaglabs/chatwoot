require 'rails_helper'

# Payloads follow Meta's "User-initiated calls" webhook examples (connect / terminate).
describe Whatsapp::VoiceCalls::WebhookService do
  let!(:channel) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).tap do |ch|
      ch.update!(provider_config: ch.provider_config.merge('receive_voice_calls' => true))
    end
  end
  let(:inbox) { channel.inbox }
  let(:agent) { create(:user, account: channel.account, role: :agent) }
  let(:call_id) { 'wacid.HBgLMTIxNTU1MDc2MDYVAgARGBI4QjVFMUNFQkE2RDdCQUIxNDQA' }
  let(:sdp_offer) { "v=0\r\no=- 7669997803033704573 2 IN IP4 127.0.0.1\r\na=ice-lite\r\n" }

  def webhook(value)
    { object: 'whatsapp_business_account',
      entry: [{ id: 'WABA_ID', changes: [{ field: 'calls', value: value }] }] }.with_indifferent_access
  end

  def connect_payload(extra = {})
    webhook(
      messaging_product: 'whatsapp',
      metadata: { display_phone_number: channel.phone_number.delete('+'), phone_number_id: channel.provider_config['phone_number_id'] },
      contacts: [{ profile: { name: 'Maria Cliente' }, wa_id: '5511999990000' }],
      calls: [{
        id: call_id, from: '5511999990000', to: channel.phone_number.delete('+'), event: 'connect',
        timestamp: '1671644824', direction: 'USER_INITIATED',
        session: { sdp_type: 'offer', sdp: sdp_offer }
      }.merge(extra)]
    )
  end

  def terminate_payload(call_extra = {}, value_extra = {})
    webhook({
      messaging_product: 'whatsapp',
      metadata: { display_phone_number: channel.phone_number.delete('+'), phone_number_id: channel.provider_config['phone_number_id'] },
      calls: [{
        id: call_id, from: '5511999990000', to: channel.phone_number.delete('+'), event: 'terminate',
        direction: 'USER_INITIATED', timestamp: '1671644824'
      }.merge(call_extra)]
    }.merge(value_extra))
  end

  def perform(payload)
    described_class.new(inbox: inbox, params: payload).perform
  end

  before do
    create(:inbox_member, inbox: inbox, user: agent)
  end

  describe 'connect' do
    it 'stores the ringing call and rings the agents of the inbox' do
      expect { perform(connect_payload) }
        .to change(WhatsappVoiceCall, :count).by(1)
        .and have_enqueued_job(ActionCableBroadcastJob).with(array_including(agent.pubsub_token), 'whatsapp_voice_call.ringing', anything)
        .and have_enqueued_job(Whatsapp::VoiceCalls::RingTimeoutJob)

      call = WhatsappVoiceCall.last
      expect(call).to be_ringing
      expect(call.sdp_offer).to eq(sdp_offer)
    end

    it 'rings the administrators even when the inbox has no agents, and nobody else' do
      admin = create(:user, account: channel.account, role: :administrator)
      create(:user, account: channel.account, role: :agent)
      create(:user, account: create(:account), role: :administrator)
      inbox.inbox_members.destroy_all

      expect { perform(connect_payload) }
        .to have_enqueued_job(ActionCableBroadcastJob).with([admin.pubsub_token], 'whatsapp_voice_call.ringing', anything).once
    end

    it 'rings everyone who can answer, whatever their status' do
      busy_agent = create(:user, account: channel.account, role: :agent)
      offline_admin = create(:user, account: channel.account, role: :administrator)
      create(:inbox_member, inbox: inbox, user: busy_agent)
      busy_agent.account_users.first.update!(availability: :busy)
      offline_admin.account_users.first.update!(availability: :offline)

      expect { perform(connect_payload) }
        .to have_enqueued_job(ActionCableBroadcastJob)
        .with(contain_exactly(agent.pubsub_token, busy_agent.pubsub_token, offline_admin.pubsub_token), 'whatsapp_voice_call.ringing', anything).once
    end

    it 'rings an administrator who is also an agent of the inbox only once' do
      admin = create(:user, account: channel.account, role: :administrator)
      create(:inbox_member, inbox: inbox, user: admin)

      expect { perform(connect_payload) }
        .to have_enqueued_job(ActionCableBroadcastJob)
        .with(contain_exactly(agent.pubsub_token, admin.pubsub_token), 'whatsapp_voice_call.ringing', anything).once
    end

    it 'creates the contact, the conversation and the activity line' do
      perform(connect_payload)

      call = WhatsappVoiceCall.last
      expect(call.contact.name).to eq('Maria Cliente')
      expect(call.contact.phone_number).to eq('+5511999990000')
      expect(call.conversation.inbox).to eq(inbox)
      expect(call.message).to be_activity
      expect(call.message.content_attributes['whatsapp_voice_call']).to include(
        'id' => call.id, 'display_id' => call.display_id, 'status' => 'ringing'
      )
    end

    it 'reuses the open conversation of the contact' do
      perform(connect_payload)
      first_conversation = WhatsappVoiceCall.last.conversation

      perform(connect_payload(id: 'wacid.second'))
      expect(WhatsappVoiceCall.last.conversation).to eq(first_conversation)
    end

    it 'handles a caller identified only by BSUID' do
      payload = connect_payload(from: nil, from_user_id: 'BR.12345678901234567890')
      payload[:entry][0][:changes][0][:value][:contacts] = [{ profile: { name: 'Sem Telefone' }, user_id: 'BR.12345678901234567890' }]

      expect { perform(payload) }.to change(WhatsappVoiceCall, :count).by(1)
      expect(WhatsappVoiceCall.last.contact.name).to eq('Sem Telefone')
      expect(WhatsappVoiceCall.last.details['from_user_id']).to eq('BR.12345678901234567890')
    end

    it 'ignores a duplicated connect webhook' do
      perform(connect_payload)
      expect { perform(connect_payload) }.not_to change(WhatsappVoiceCall, :count)
    end

    it 'ignores calls when "Receber ligações" is off' do
      channel.update!(provider_config: channel.provider_config.merge('receive_voice_calls' => false))
      expect { perform(connect_payload) }.not_to change(WhatsappVoiceCall, :count)
    end

    it 'ignores business-initiated calls' do
      expect { perform(connect_payload(direction: 'BUSINESS_INITIATED')) }.not_to change(WhatsappVoiceCall, :count)
    end
  end

  describe 'terminate' do
    before { perform(connect_payload) }

    let(:call) { WhatsappVoiceCall.find_by(provider_call_id: call_id) }

    it 'marks an answered call as completed with its duration' do
      call.update!(status: 'in_progress', agent: agent, answered_at: 3.minutes.ago)
      perform(terminate_payload(status: ['COMPLETED'], start_time: '1671644824', end_time: '1671644959', duration: 135))

      call.reload
      expect(call).to be_completed
      expect(call.duration_seconds).to eq(135)
      expect(call.sdp_offer).to be_nil
      expect(call.message.reload.content).to include('2:15')
    end

    it 'marks an unanswered call as missed' do
      expect { perform(terminate_payload(status: ['FAILED'])) }
        .to have_enqueued_job(ActionCableBroadcastJob).with(anything, 'whatsapp_voice_call.updated', anything)

      expect(call.reload).to be_missed
      expect(call.message.reload.content).to eq(I18n.t('whatsapp_voice_calls.log.missed'))
    end

    it 'keeps a rejected call as rejected' do
      call.update!(status: 'rejected', agent: agent)
      perform(terminate_payload(status: ['COMPLETED']))
      expect(call.reload).to be_rejected
    end

    it 'stores the error of a failed answered call' do
      call.update!(status: 'in_progress', agent: agent, answered_at: Time.zone.now)
      error = { code: 138_021, message: 'Call failed', error_data: { details: 'Media timeout' } }
      perform(terminate_payload({ status: ['FAILED'], duration: 0 }, errors: [error]))

      call.reload
      expect(call).to be_failed
      expect(call.error_code).to eq(138_021)
      expect(call.error_message).to eq('Media timeout')
    end

    it 'ignores a terminate for an unknown call' do
      expect { perform(terminate_payload(id: 'wacid.unknown', status: ['COMPLETED'])) }.not_to raise_error
    end
  end
end
