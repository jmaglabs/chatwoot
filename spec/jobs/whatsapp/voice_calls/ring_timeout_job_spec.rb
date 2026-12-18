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

  context 'with a call made by an agent' do
    let(:outbound_call) do
      WhatsappVoiceCall.create!(account: channel.account, inbox: channel.inbox, provider_call_id: 'wacid.out', direction: 'outbound',
                                status: 'dialing', sdp_offer: 'v=0', sdp_answer: 'v=0 answer')
    end
    let(:meta_url) { "https://graph.facebook.com/v23.0/#{channel.provider_config['phone_number_id']}/calls" }
    let(:settings_url) { meta_url.sub(%r{/calls\z}, '/settings') }
    let(:sip_on) { { calling: { status: 'ENABLED', sip: { status: 'ENABLED', servers: [{ hostname: 'sip.example.com' }] } } } }

    before do
      stub_request(:get, settings_url).to_return(status: 200, body: '{"calling":{"status":"ENABLED"}}',
                                                 headers: { 'Content-Type' => 'application/json' })
    end

    it 'gives up on an unanswered call and hangs up at Meta' do
      stub = stub_request(:post, meta_url).with(body: hash_including('call_id' => 'wacid.out', 'action' => 'terminate'))
                                          .to_return(status: 200, body: '{"success":true}', headers: { 'Content-Type' => 'application/json' })

      described_class.perform_now(outbound_call.id)

      expect(stub).to have_been_made
      expect(outbound_call.reload).to be_missed
      expect(outbound_call.sdp_answer).to be_nil
    end

    it 'still closes the call when Meta refuses the hang up' do
      stub_request(:post, meta_url).to_return(status: 400, body: '{"error":{"message":"gone"}}', headers: { 'Content-Type' => 'application/json' })
      described_class.perform_now(outbound_call.id)
      expect(outbound_call.reload).to be_missed
    end

    context 'when the number is tied to another calling system (SIP)' do
      before do
        stub_request(:post, meta_url).to_return(status: 200, body: '{"success":true}', headers: { 'Content-Type' => 'application/json' })
        stub_request(:get, settings_url).to_return(status: 200, body: sip_on.to_json, headers: { 'Content-Type' => 'application/json' })
      end

      it 'keeps that as the reason of a call Meta never sent an event about' do
        described_class.perform_now(outbound_call.id)
        expect(outbound_call.reload).to be_missed
        expect(outbound_call.push_payload).to include(problem: 'sip_active')
      end

      it 'does not ask when the customer phone rang' do
        outbound_call.update!(meta_status: 'RINGING')
        described_class.perform_now(outbound_call.id)
        expect(outbound_call.reload).to be_missed
        expect(outbound_call.push_payload).to include(problem: nil)
        expect(a_request(:get, settings_url)).not_to have_been_made
      end
    end
  end
end
