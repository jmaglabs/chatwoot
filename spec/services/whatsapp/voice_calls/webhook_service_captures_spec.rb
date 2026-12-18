require 'rails_helper'

# Payloads follow Meta's "Call recording" and "Call transcription" webhook examples, with the event name that Meta really sends.
describe Whatsapp::VoiceCalls::WebhookService do
  let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:inbox) { channel.inbox }
  let(:conversation) { create(:conversation, account: channel.account, inbox: inbox) }
  let(:direction) { 'inbound' }
  let!(:call) do
    WhatsappVoiceCall.create!(account: channel.account, inbox: inbox, contact: conversation.contact, conversation: conversation,
                              direction: direction, status: 'completed', provider_call_id: 'wacid.FICTICIO', duration_seconds: 65)
  end
  let(:recording) do
    { event: 'call_recording_available',
      call_recording: { type: 'audio', audio: { id: '111', sha256: 'abc=', mime_type: 'audio/ogg; codecs=opus', url: 'https://meta.example.com/a' } } }
  end
  let(:transcript) do
    { event: 'call_transcript_available',
      call_transcript: { document: { id: '222', sha256: 'def=', mime_type: 'application/json', url: 'https://meta.example.com/t' } } }
  end
  let(:download_job) { Whatsapp::VoiceCalls::CaptureDownloadJob }

  def perform(*events, id: 'wacid.FICTICIO', inbox: self.inbox)
    calls = events.map { |event| { id: id, from: '5511999990000', timestamp: '1728932177' }.merge(event) }
    params = { object: 'whatsapp_business_account',
               entry: [{ id: 'WABA_ID', changes: [{ field: 'calls', value: { messaging_product: 'whatsapp', calls: calls } }] }] }
    described_class.new(inbox: inbox, params: params.with_indifferent_access).perform
  end

  %w[inbound outbound].each do |way|
    context "with an #{way} call" do
      let(:direction) { way }

      it 'shows the recording as pending in the conversation and downloads it in a job', :aggregate_failures do
        expect { perform(recording) }.to have_enqueued_job(download_job).with(call.id, 'recording').once

        expect(call.reload.capture('recording')).to eq('media_id' => '111', 'sha256' => 'abc=', 'status' => 'pending')
        expect(call).to be_completed
        expect(call.message.content_attributes['whatsapp_voice_call']).to include('id' => call.id, 'recording' => 'pending')
        expect(call.message.content_attributes.to_json).not_to include('meta.example.com')
      end
    end
  end

  it 'accepts the transcript before the recording and both in the same request', :aggregate_failures do
    expect { perform(transcript, recording) }.to have_enqueued_job(download_job).exactly(:twice)
    expect(call.reload.capture_states).to eq('recording' => 'pending', 'transcript' => 'pending')
    expect(conversation.messages.activity.count).to eq(1)
  end

  it 'takes the transcript with the event name of the documentation too', :aggregate_failures do
    documented = transcript.merge(event: 'call_transcription_available')
    expect { perform(documented) }.to have_enqueued_job(download_job).with(call.id, 'transcript').once
    expect { perform(transcript) }.not_to have_enqueued_job(download_job)
    expect(call.reload.capture_states).to eq('transcript' => 'pending')
  end

  it 'ignores an event that Meta sends again' do
    perform(recording)
    expect { perform(recording) }.not_to have_enqueued_job(download_job)

    call.reload.update!(details: call.details.deep_merge('recording' => { 'status' => 'ready' }))
    expect { perform(recording) }.not_to have_enqueued_job(download_job)
  end

  it 'tries again when the download had failed' do
    perform(recording)
    call.reload.fail_capture!('recording')
    expect { perform(recording) }.to have_enqueued_job(download_job).once
  end

  it 'never touches a call of another inbox nor creates one', :aggregate_failures do
    other = create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox

    expect { perform(recording, inbox: other) }.not_to have_enqueued_job(download_job)
    expect { perform(recording, id: 'wacid.OUTRA') }.not_to change(WhatsappVoiceCall, :count)
    expect(call.reload.capture_states).to be_empty
  end

  it 'ignores an event without the file or of a deleted conversation', :aggregate_failures do
    expect { perform(recording.except(:call_recording)) }.not_to have_enqueued_job(download_job)
    call.update!(conversation: nil)
    expect { perform(recording) }.not_to have_enqueued_job(download_job)
  end
end
