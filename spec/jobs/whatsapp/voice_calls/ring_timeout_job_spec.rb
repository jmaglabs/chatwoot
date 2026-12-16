require 'rails_helper'

RSpec.describe Whatsapp::VoiceCalls::RingTimeoutJob do
  let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:call) do
    WhatsappVoiceCall.create!(account: channel.account, inbox: channel.inbox, provider_call_id: 'wacid.timeout', sdp_offer: 'v=0')
  end

  it 'runs on the high queue' do
    expect { described_class.perform_later(call.id) }.to have_enqueued_job(described_class).on_queue('high')
  end

  it 'marks a call that is still ringing as missed' do
    described_class.perform_now(call.id)
    expect(call.reload).to be_missed
    expect(call.ended_at).to be_present
    expect(call.sdp_offer).to be_nil
  end

  it 'leaves an answered call alone' do
    call.update!(status: 'in_progress', answered_at: Time.zone.now)
    described_class.perform_now(call.id)
    expect(call.reload).to be_in_progress
  end

  it 'does nothing for a deleted call' do
    expect { described_class.perform_now(0) }.not_to raise_error
  end
end
