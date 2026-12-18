require 'rails_helper'

# Made-up calls only: nothing here reaches Meta.
RSpec.describe Whatsapp::VoiceCalls::MissingCapturesJob do
  let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:conversation) { create(:conversation, account: channel.account, inbox: channel.inbox) }
  let(:requested) { { 'captures_requested' => %w[recording transcript] } }
  let(:answered_at) { 1.minute.ago }
  let(:call) do
    WhatsappVoiceCall.create!(account: channel.account, inbox: channel.inbox, contact: conversation.contact, conversation: conversation,
                              status: 'in_progress', provider_call_id: 'wacid.FICTICIO', answered_at: answered_at, details: requested)
  end

  def finish!
    call.update!(status: 'completed', ended_at: Time.zone.now, duration_seconds: 18)
    Whatsapp::VoiceCalls::Notifier.new(call).updated!
  end

  def line
    call.reload.message.content_attributes['whatsapp_voice_call']
  end

  def run_after(time)
    travel_to(time.from_now) { described_class.perform_now(call.id) }
  end

  it 'runs ten minutes after the end of an answered call' do
    freeze_time do
      expect { finish! }.to have_enqueued_job(described_class).with(call.id).at(10.minutes.from_now + 5.seconds).once
    end
  end

  it 'says what Meta did not send, only after the ten minutes', :aggregate_failures do
    finish!
    run_after(9.minutes)
    expect(line).not_to include('recording', 'transcript')

    run_after(11.minutes)
    expect(line).to include('recording' => 'missing', 'transcript' => 'missing')
  end

  it 'leaves alone the file that came, and a late one replaces the notice', :aggregate_failures do
    finish!
    call.expect_capture!('recording', { id: '111', sha256: 'abc' })
    run_after(11.minutes)
    expect(line).to include('recording' => 'pending', 'transcript' => 'missing')

    travel_to(20.minutes.from_now) do
      call.expect_capture!('transcript', { id: '222', sha256: 'def' })
      Whatsapp::VoiceCalls::Notifier.new(call).captures_updated!
      expect(line).to include('transcript' => 'pending')
    end
  end

  context 'when only the transcript was asked for' do
    let(:requested) { { 'captures_requested' => ['transcript'] } }

    it 'says nothing about the recording, even if the inbox records by now', :aggregate_failures do
      channel.provider_config['record_voice_calls'] = true
      channel.save!(validate: false)
      finish!
      run_after(11.minutes)
      expect(line).to include('transcript' => 'missing')
      expect(line).not_to include('recording')
    end
  end

  [nil, []].each do |value|
    context "when the call keeps #{value.inspect} as what was asked for" do
      let(:requested) { { 'captures_requested' => value }.compact }

      it 'has no notice and no job', :aggregate_failures do
        expect { finish! }.not_to have_enqueued_job(described_class)
        run_after(11.minutes)
        expect(line).not_to include('recording', 'transcript')
      end
    end
  end

  context 'when nobody answered' do
    let(:answered_at) { nil }

    it 'has no notice and no job', :aggregate_failures do
      expect { finish! }.not_to have_enqueued_job(described_class)
      run_after(11.minutes)
      expect(line).not_to include('recording', 'transcript')
    end
  end

  it 'does nothing for a call or a conversation that was deleted', :aggregate_failures do
    finish!
    call.update!(conversation: nil)
    expect { run_after(11.minutes) }.not_to raise_error
    expect { described_class.perform_now(0) }.not_to raise_error
  end
end
