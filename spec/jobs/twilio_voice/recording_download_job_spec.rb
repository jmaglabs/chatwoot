require 'rails_helper'

RSpec.describe TwilioVoice::RecordingDownloadJob do
  include_context 'with Twilio voice encryption'

  let(:channel) { create(:channel_twilio_voice) }
  let(:conversation) { create(:conversation, account: channel.account, inbox: channel.inbox) }
  let(:sids) { Array.new(2) { "RE#{SecureRandom.hex(16)}" } }
  let(:call) do
    create(:twilio_voice_call, inbox: channel.inbox, conversation: conversation, status: 'completed', recording_sid: sids.first,
                               details: { 'recording_sids' => sids })
  end
  let(:audio) { 'ID3 áudio fictício'.b }

  def twilio_url(sid)
    "https://api.twilio.com/2010-04-01/Accounts/#{channel.account_sid}/Recordings/#{sid}.mp3"
  end

  def stub_audio(sid, body = audio)
    stub_request(:get, twilio_url(sid)).with(basic_auth: [channel.api_key_sid, channel.api_key_secret]).to_return(status: 200, body: body)
  end

  it 'keeps each part of a transferred call, in any order', :aggregate_failures do
    stub_audio(sids.first, 'parte 1')
    stub_audio(sids.last, 'parte 2')

    sids.reverse_each { |sid| described_class.perform_now(call.id, sid) }

    expect(call.reload.recordings.count).to eq(2)
    expect(sids.map { |sid| call.stored_recording(sid).download }).to eq(['parte 1', 'parte 2'])
    expect(call.stored_recording(sids.first).content_type).to eq('audio/mpeg')
  end

  it 'does not copy again what is already here', :aggregate_failures do
    request = stub_audio(sids.first)

    2.times { described_class.perform_now(call.id, sids.first) }

    expect(request).to have_been_requested.once
    expect(call.reload.recordings.count).to eq(1)
  end

  it 'keeps one copy when another job finished first', :aggregate_failures do
    stub_request(:get, twilio_url(sids.first)).to_return do
      other = ActiveStorage::Blob.create_and_upload!(io: StringIO.new('primeira'), filename: "#{sids.first}.mp3", identify: false)
      TwilioVoiceCall.find(call.id).store_recording!(sids.first, other)
      { status: 200, body: audio }
    end

    described_class.perform_now(call.id, sids.first)

    expect(call.reload.recordings.sole.download).to eq('primeira')
    expect(ActiveStorage::Blob.where(filename: "#{sids.first}.mp3").count).to eq(1)
  end

  it 'tries again when Twilio fails, does not answer or sends a cut file', :aggregate_failures do
    cut = { status: 200, body: 'cut', headers: { 'Content-Length' => '900' } }
    [{ status: 500 }, { status: 404 }, { status: 200, body: '' }, cut].each do |answer|
      stub_request(:get, twilio_url(sids.first)).to_return(answer)
      expect { described_class.perform_now(call.id, sids.first) }.to have_enqueued_job(described_class).with(call.id, sids.first)
    end
    [Net::ReadTimeout, Errno::ECONNRESET, EOFError].each do |error|
      stub_request(:get, twilio_url(sids.first)).to_raise(error)
      expect { described_class.perform_now(call.id, sids.first) }.to have_enqueued_job(described_class).with(call.id, sids.first)
    end
    expect(call.reload.recordings).not_to be_attached
  end

  it 'tries again when the storage fails', :aggregate_failures do
    stub_audio(sids.first)
    allow(ActiveStorage::Blob.service).to receive(:upload).and_raise(Errno::ECONNREFUSED)

    expect { described_class.perform_now(call.id, sids.first) }.to have_enqueued_job(described_class)
    expect(call.reload.recordings).not_to be_attached
  end

  it 'refuses a file over the limit' do
    stub_const('TwilioVoice::RecordingFetcher::MAX_SIZE', 5)
    stub_audio(sids.first)

    expect { described_class.perform_now(call.id, sids.first) }.to have_enqueued_job(described_class)
  end

  it 'gives up after the last try and leaves the original to be heard', :aggregate_failures do
    stub_request(:get, twilio_url(sids.first)).to_return(status: 500)
    allow(Rails.logger).to receive(:error)
    job = described_class.new(call.id, sids.first)
    job.exception_executions = { '[TwilioVoice::RecordingFetcher::Error]' => 14 }

    expect { job.perform_now }.not_to have_enqueued_job(described_class)
    expect(Rails.logger).to have_received(:error).with(/recording not copied/)
    expect(call.reload.recording_sids).to eq(sids)
  end

  it 'does not bring back the copy of deleted data', :aggregate_failures do
    request = stub_audio(sids.first)
    call.purge_recordings!
    described_class.perform_now(call.id, sids.first)
    call.update!(details: { 'recording_sids' => sids }, conversation: nil)
    described_class.perform_now(call.id, sids.first)

    expect(request).not_to have_been_requested
    expect(call.reload.recordings).not_to be_attached
  end

  it 'keeps nothing when the conversation is deleted during the download', :aggregate_failures do
    stub_request(:get, twilio_url(sids.first)).to_return do
      TwilioVoiceCall.where(id: call.id).update_all(conversation_id: nil) # rubocop:disable Rails/SkipsModelValidations
      { status: 200, body: audio }
    end

    described_class.perform_now(call.id, sids.first)

    expect(call.reload.recordings).not_to be_attached
    expect(ActiveStorage::Blob.where(filename: "#{sids.first}.mp3")).to be_empty
  end

  it 'deletes our copy with the conversation, never the original', :aggregate_failures do
    stub_audio(sids.first)
    described_class.perform_now(call.id, sids.first)

    perform_enqueued_jobs { conversation.destroy! }

    expect(call.reload.recordings).not_to be_attached
    expect(ActiveStorage::Blob.where(filename: "#{sids.first}.mp3")).to be_empty
    expect(call.recording_sid).to eq(sids.first)
    expect(a_request(:delete, /twilio/)).not_to have_been_made
  end

  it 'keeps nothing when the call itself is deleted during the download', :aggregate_failures do
    stub_request(:get, twilio_url(sids.first)).to_return do
      TwilioVoiceCall.where(id: call.id).delete_all
      { status: 200, body: audio }
    end

    expect { described_class.perform_now(call.id, sids.first) }.not_to have_enqueued_job(described_class)
    expect(ActiveStorage::Blob.where(filename: "#{sids.first}.mp3")).to be_empty
  end

  it 'does not copy a recording that arrives after the data was deleted', :aggregate_failures do
    call.update!(recording_sid: nil, details: {})
    call.purge_recordings!
    params = { 'RecordingStatus' => 'completed', 'RecordingSid' => sids.first, 'RecordingDuration' => '5' }

    expect { TwilioVoice::StatusUpdate.new(call, params).recording }.not_to have_enqueued_job(described_class)
    expect(call.reload.recording_sids).to eq([sids.first])
  end
end
