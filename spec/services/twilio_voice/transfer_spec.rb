require 'rails_helper'

# Twilio is never called: REST calls are stubbed with WebMock and webhooks are fed to the services directly.
RSpec.describe TwilioVoice::Transfer do
  include_context 'with Twilio voice encryption'

  let(:account) { create(:account) }
  let(:channel) { create(:channel_twilio_voice, account: account, ring_seconds: 20) }
  let(:inbox) { channel.inbox }
  let(:ana) { create(:user, account: account, role: :agent, name: 'Ana', display_name: 'Ana') }
  let(:bia) { create(:user, account: account, role: :agent, name: 'Bia', display_name: 'Bia') }
  let(:statuses) { { ana.id.to_s => 'online', bia.id.to_s => 'online' } }
  let(:call) do
    create(:twilio_voice_call, inbox: inbox, status: 'in_progress', agent: ana, provider_call_id: 'CAcustomer',
                               answered_at: 1.minute.ago, details: { 'agent_call_sid' => 'CAana' })
  end
  let(:customer_url) { "https://api.twilio.com/2010-04-01/Accounts/#{channel.account_sid}/Calls/CAcustomer.json" }
  let!(:customer_leg) { stub_request(:post, customer_url).to_return(status: 200, body: { sid: 'CAcustomer' }.to_json) }
  let(:service) { described_class.new(call) }

  before do
    create(:inbox_member, inbox: inbox, user: ana)
    create(:inbox_member, inbox: inbox, user: bia)
    allow(OnlineStatusTracker).to receive(:get_available_users).and_return(statuses)
  end

  def sent_twiml(text)
    a_request(:post, customer_url).with { |request| URI.decode_www_form(request.body).to_h['Twiml'].to_s.include?(text) }
  end

  def conference_event(event, params = {})
    TwilioVoice::StatusUpdate.new(TwilioVoiceCall.find(call.id), { 'StatusCallbackEvent' => event }.merge(params)).conference
  end

  def browser_connects(user, call_sid)
    identity = "client:#{Channel::TwilioVoice.identity_for(user, account.id)}"
    TwilioVoice::Connect.new(call: TwilioVoiceCall.find(call.id), params: { 'From' => identity, 'CallSid' => call_sid }).perform
  end

  describe '#targets' do
    it 'lists the people of the inbox, the ones who can answer first' do
      caio = create(:user, account: account, role: :agent, name: 'Caio', display_name: 'Caio')
      dani = create(:user, account: account, role: :administrator, name: 'Dani', display_name: 'Dani')
      create(:inbox_member, inbox: inbox, user: caio)
      create(:user, account: account, role: :agent, name: 'Fora da caixa')
      statuses[caio.id.to_s] = 'online'
      create(:twilio_voice_call, inbox: inbox, status: 'in_progress', agent: bia)

      expect(service.targets(ana).map { |row| row.slice(:id, :availability_status, :busy) }).to eq(
        [{ id: caio.id, availability_status: 'online', busy: false }, { id: bia.id, availability_status: 'online', busy: true },
         { id: dani.id, availability_status: 'offline', busy: false }]
      )
    end
  end

  describe '#start!' do
    it 'moves the customer to a new conference with hold music and rings only the chosen agent' do
      old_conference = call.conference_name

      expect { service.start!(from: ana, to: bia) }
        .to have_enqueued_job(ActionCableBroadcastJob).with([bia.pubsub_token], 'twilio_voice_call.ringing', anything).once
        .and have_enqueued_job(TwilioVoice::TransferTimeoutJob)

      call.reload
      expect(call.conference_name).not_to eq(old_conference)
      expect(sent_twiml(call.conference_name)).to have_been_made.once
      expect(call).to have_attributes(status: 'in_progress', agent_id: ana.id, expected_agent_id: bia.id)
      expect(call.push_payload[:transfer]).to include(state: 'ringing', returned: false, from_agent_name: 'Ana', to_agent_name: 'Bia')
    end

    it 'explains why it is refused and leaves the call alone' do
      outsider = create(:user, account: account, role: :agent)
      blocked = lambda do |from, to|
        service.start!(from: from, to: to)
      rescue described_class::Blocked => e
        e.reason
      end

      expect(blocked.call(bia, ana)).to eq('not_transferable')
      expect([blocked.call(ana, outsider), blocked.call(ana, ana), blocked.call(ana, nil)]).to all(eq('not_inbox_member'))
      statuses[bia.id.to_s] = 'busy'
      expect(blocked.call(ana, bia)).to eq('agent_unavailable')
      statuses[bia.id.to_s] = 'online'
      create(:twilio_voice_call, inbox: inbox, status: 'in_progress', agent: bia)
      expect(blocked.call(ana, bia)).to eq('agent_busy')
      expect(call.reload.transfer).to be_nil
      expect(customer_leg).not_to have_been_requested
    end

    it 'keeps the call with the agent when Twilio refuses to move the customer' do
      stub_request(:post, customer_url).to_return(status: 400, body: { code: 21_220, message: 'not in progress' }.to_json)
      before = call.attributes.slice('conference_name', 'details')

      expect { service.start!(from: ana, to: bia) }.to raise_error(described_class::Blocked, 'twilio_error')
      expect(call.reload.attributes.slice('conference_name', 'details')).to eq(before)
    end
  end

  describe 'the new agent answers' do
    it 'ignores the end of the old conference' do
      old_conference = call.conference_name
      service.start!(from: ana, to: bia)
      conference_event('conference-end', 'FriendlyName' => old_conference)

      expect(call.reload.status).to eq('in_progress')
    end

    it 'lets only the chosen agent in, after they accept' do
      service.start!(from: ana, to: bia)

      expect(browser_connects(bia, 'CAbia')).to include('<Hangup')
      expect(described_class.new(call).accept!(ana)).to be(false)
      expect(described_class.new(call).accept!(bia)).to be(true)
      expect(browser_connects(ana, 'CAana2')).to include('<Hangup')
      expect(browser_connects(bia, 'CAbia')).to include(call.reload.conference_name)
      expect(call.agent_id).to eq(ana.id)
    end

    it 'gives the call to the new agent when they join and keeps one call with the whole talk time' do
      service.start!(from: ana, to: bia)
      described_class.new(call).accept!(bia)
      browser_connects(bia, 'CAbia')
      call.reload
      conference_event('participant-join', 'FriendlyName' => call.conference_name, 'CallSid' => 'CAbia')
      expect(call.reload).to have_attributes(agent_id: bia.id, transfer: nil, status: 'in_progress')
      expect(call.details['handoffs']).to contain_exactly(hash_including('from' => ana.id, 'to' => bia.id))

      conference_event('conference-end', 'FriendlyName' => call.conference_name)
      expect(call.reload).to have_attributes(status: 'completed', duration_seconds: be_within(3).of(60))
      expect(TwilioVoice::Notifier.new(call).log_text).to match(/\AIncoming call · 1:0\d · answered by Ana · transferred to Bia\z/)
    end

    it 'lets the new agent transfer it again' do
      service.start!(from: ana, to: bia)
      described_class.new(call).accept!(bia)
      browser_connects(bia, 'CAbia')
      described_class.new(call.reload).joined!('CAbia')

      described_class.new(call.reload).start!(from: bia, to: ana)
      expect(call.reload).to have_attributes(agent_id: bia.id, expected_agent_id: ana.id)
      expect(call.details).not_to have_key('agent_call_sid')
    end
  end

  describe 'nobody answers' do
    it 'rings for who transferred it, then plays the message and ends the call' do
      service.start!(from: ana, to: bia)
      first = call.transfer

      expect { TwilioVoice::TransferTimeoutJob.perform_now(call.id, first['id'], 'ringing') }
        .to have_enqueued_job(ActionCableBroadcastJob).with([ana.pubsub_token], 'twilio_voice_call.ringing', anything)
      back = call.reload.transfer
      expect(back).to include('from' => bia.id, 'to' => ana.id, 'returned' => true, 'state' => 'ringing')
      expect(call.status).to eq('in_progress')

      TwilioVoice::TransferTimeoutJob.perform_now(call.id, first['id'], 'ringing')
      expect(call.reload.transfer).to eq(back)

      TwilioVoice::TransferTimeoutJob.perform_now(call.id, back['id'], 'ringing')
      expect(call.reload).to have_attributes(status: 'completed', agent_id: ana.id, transfer: nil)
      expect(sent_twiml('<Say')).to have_been_made.once
    end

    it 'does not undo a transfer accepted in time' do
      service.start!(from: ana, to: bia)
      transfer = call.transfer
      described_class.new(call).accept!(bia)

      TwilioVoice::TransferTimeoutJob.perform_now(call.id, transfer['id'], 'ringing')
      expect(call.reload.transfer).to include('to' => bia.id, 'state' => 'accepting')

      TwilioVoice::TransferTimeoutJob.perform_now(call.id, transfer['id'], 'accepting')
      expect(call.reload.transfer).to include('to' => ana.id, 'returned' => true)
    end

    it 'leaves the conference behind when the chosen browser was already connecting' do
      service.start!(from: ana, to: bia)
      described_class.new(call).accept!(bia)
      browser_connects(bia, 'CAbia')
      old_conference = call.reload.conference_name
      TwilioVoice::TransferTimeoutJob.perform_now(call.id, call.transfer['id'], 'accepting')

      expect(call.reload.conference_name).not_to eq(old_conference)
      expect(sent_twiml(call.conference_name)).to have_been_made.once
      conference_event('participant-join', 'FriendlyName' => old_conference, 'CallSid' => 'CAbia')
      conference_event('conference-end', 'FriendlyName' => old_conference)
      expect(call.reload).to have_attributes(status: 'in_progress', agent_id: ana.id, expected_agent_id: ana.id)
      expect(call.transfer).to include('returned' => true, 'state' => 'ringing')
    end

    it 'rings in the same conference when Twilio refuses to move the customer back' do
      service.start!(from: ana, to: bia)
      described_class.new(call).accept!(bia)
      browser_connects(bia, 'CAbia')
      old_conference = call.reload.conference_name
      stub_request(:post, customer_url).to_return(status: 400, body: { code: 21_220, message: 'not in progress' }.to_json)

      expect { described_class.new(call).give_back!(call.transfer['id']) }
        .to have_enqueued_job(ActionCableBroadcastJob).with([ana.pubsub_token], 'twilio_voice_call.ringing', anything)
      expect(call.reload).to have_attributes(status: 'in_progress', conference_name: old_conference, expected_agent_id: ana.id)
    end

    it 'does not ring when the customer hung up while the call was going back' do
      service.start!(from: ana, to: bia)
      described_class.new(call).accept!(bia)
      browser_connects(bia, 'CAbia')
      stub_request(:post, customer_url).to_return do
        TwilioVoiceCall.find(call.id).finish!(status: 'completed')
        { status: 400, body: { code: 21_220, message: 'not in progress' }.to_json }
      end

      expect { described_class.new(call).give_back!(call.reload.transfer['id']) }
        .not_to have_enqueued_job(ActionCableBroadcastJob).with([ana.pubsub_token], 'twilio_voice_call.ringing', anything)
      expect(call.reload).to have_attributes(status: 'completed', transfer: nil)
    end

    it 'gives the call back to the same agent without counting a transfer' do
      service.start!(from: ana, to: bia)
      described_class.new(call).give_back!(call.transfer['id'])
      described_class.new(call).accept!(ana)
      browser_connects(ana, 'CAana2')
      conference_event('participant-join', 'FriendlyName' => call.reload.conference_name, 'CallSid' => 'CAana2')

      expect(call.reload).to have_attributes(agent_id: ana.id, transfer: nil, status: 'in_progress')
      expect(call.details['handoffs']).to eq([])
    end

    it 'ends as completed when the customer gives up while it rings' do
      service.start!(from: ana, to: bia)
      TwilioVoice::StatusUpdate.new(call, { 'CallSid' => 'CAcustomer', 'CallStatus' => 'completed' }).call_status

      expect(call.reload).to have_attributes(status: 'completed', transfer: nil)
      expect(call.push_payload[:transfer]).to be_nil
    end
  end

  describe 'a call the agent made' do
    let(:call) do
      create(:twilio_voice_call, inbox: inbox, direction: 'outbound', status: 'in_progress', agent: ana, answered_at: 1.minute.ago,
                                 provider_call_id: 'CAbrowser', customer_call_sid: 'CAcustomer', to_number: '+5511987654321')
    end

    it 'survives the end of the first browser leg and ends with the customer leg' do
      service.start!(from: ana, to: bia)
      updates = ->(params) { TwilioVoice::StatusUpdate.new(TwilioVoiceCall.find(call.id), params) }
      updates.call('CallSid' => 'CAbrowser', 'DialCallSid' => 'CAcustomer', 'DialCallStatus' => 'completed').dial_complete
      updates.call('CallSid' => 'CAbrowser', 'CallStatus' => 'completed').call_status
      expect(call.reload.status).to eq('in_progress')

      described_class.new(call).accept!(bia)
      expect(browser_connects(bia, 'CAbia')).to include(call.reload.conference_name)
      expect(call.main_call_sid).to eq('CAcustomer')

      updates.call('CallSid' => 'CAcustomer', 'CallStatus' => 'completed', 'CallDuration' => '95').call_status
      expect(call.reload).to have_attributes(status: 'completed', duration_seconds: 95)
    end
  end

  it 'keeps the recordings of both agents' do
    call.update!(conversation: create(:conversation, account: account, inbox: inbox))
    sids = Array.new(2) { "RE#{SecureRandom.hex(16)}" }
    (sids + [sids.last]).each do |sid|
      TwilioVoice::StatusUpdate.new(TwilioVoiceCall.find(call.id), { 'RecordingStatus' => 'completed', 'RecordingSid' => sid,
                                                                     'RecordingDuration' => '30' }).recording
    end

    expect(call.reload).to have_attributes(recording_sid: sids.first, recording_sids: sids, recording_duration: 60)
    expect(call.push_payload[:recordings_count]).to eq(2)
    expect(call.message.content_attributes['twilio_voice_call']).to include(
      'display_id' => call.display_id, 'has_recording' => true, 'recording_parts' => 2
    )
  end
end
