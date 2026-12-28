require 'rails_helper'

RSpec.describe Whatsapp::VoiceCalls::CaptureDownloadJob do
  let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:conversation) { create(:conversation, account: channel.account, inbox: channel.inbox) }
  let(:audio) { 'OggS audio fictício' }
  let(:sha256) { Digest::SHA256.hexdigest(audio) }
  let(:call) do
    WhatsappVoiceCall.create!(account: channel.account, inbox: channel.inbox, conversation: conversation, status: 'completed',
                              provider_call_id: 'wacid.FICTICIO',
                              details: { 'recording' => { 'media_id' => '111', 'sha256' => sha256, 'status' => 'pending' } })
  end
  let(:auth) { { 'Authorization' => "Bearer #{channel.provider_config['api_key']}" } }
  let(:media_url) { 'https://graph.facebook.com/v23.0/111' }
  let(:file_url) { 'https://lookaside.example.com/attachments/?mid=1' }
  let!(:media_request) do
    stub_request(:get, media_url).with(headers: auth)
                                 .to_return(status: 200, body: { url: file_url }.to_json, headers: { 'Content-Type' => 'application/json' })
  end
  let!(:file_request) { stub_request(:get, file_url).with(headers: auth).to_return(status: 200, body: audio) }

  it 'asks Meta for a new link, checks the file and keeps it in our storage', :aggregate_failures do
    described_class.perform_now(call.id, 'recording')

    expect(media_request).to have_been_requested.once
    expect(file_request).to have_been_requested.once
    expect(call.reload).to be_capture_ready('recording')
    expect(call.recording.download.force_encoding('UTF-8')).to eq(audio)
    expect(call.recording.content_type).to eq('audio/ogg')
    expect(call.message.content_attributes['whatsapp_voice_call']).to include('recording' => 'ready')
  end

  context 'when the hash comes in base64, as in the example of the Meta docs' do
    let(:sha256) { Digest::SHA256.base64digest(audio) }

    it 'keeps the file' do
      described_class.perform_now(call.id, 'recording')

      expect(call.reload).to be_capture_ready('recording')
    end
  end

  it 'does not download again what is already here' do
    2.times { described_class.perform_now(call.id, 'recording') }

    expect(file_request).to have_been_requested.once
    expect(ActiveStorage::Attachment.where(record: call).count).to eq(1)
  end

  context 'when the file does not match its sha256' do
    let(:sha256) { Digest::SHA256.hexdigest('outro arquivo') }

    it 'keeps nothing and tries again later', :aggregate_failures do
      expect { described_class.perform_now(call.id, 'recording') }.to have_enqueued_job(described_class).with(call.id, 'recording')
      expect(call.reload.recording).not_to be_attached
      expect(call.capture('recording')['status']).to eq('pending')
    end
  end

  it 'tries again when Meta refuses the link, does not answer or the file is gone', :aggregate_failures do
    [-> { stub_request(:get, media_url).to_return(status: 401, body: '{"error":{"code":190}}', headers: { 'Content-Type' => 'application/json' }) },
     -> { stub_request(:get, media_url).to_raise(Errno::EHOSTUNREACH) }].each do |failure|
      failure.call
      expect { described_class.perform_now(call.id, 'recording') }.to have_enqueued_job(described_class)
    end
    media_request.to_return(status: 200, body: { url: file_url }.to_json, headers: { 'Content-Type' => 'application/json' })
    stub_request(:get, media_url).to_return(status: 200, body: { url: file_url }.to_json, headers: { 'Content-Type' => 'application/json' })
    stub_request(:get, file_url).to_return(status: 404)
    expect { described_class.perform_now(call.id, 'recording') }.to have_enqueued_job(described_class)
  end

  it 'says in the conversation that it gave up', :aggregate_failures do
    stub_request(:get, media_url).to_timeout
    perform_enqueued_jobs(only: described_class) { described_class.perform_later(call.id, 'recording') }

    expect(call.reload.capture('recording')['status']).to eq('failed')
    expect(call.message.content_attributes['whatsapp_voice_call']).to include('recording' => 'failed')
  end

  it 'tries again and gives up the same way when our storage fails', :aggregate_failures do
    allow(ActiveStorage::Blob.service).to receive(:upload).and_raise(Errno::ENOSPC)
    expect { described_class.perform_now(call.id, 'recording') }.to have_enqueued_job(described_class).with(call.id, 'recording')
    expect(call.reload.capture('recording')['status']).to eq('pending')

    perform_enqueued_jobs(only: described_class) { described_class.perform_later(call.id, 'recording') }
    expect(call.reload.capture('recording')['status']).to eq('failed')
    expect(ActiveStorage::Blob.where(filename: "call-#{call.id}.ogg")).to be_empty
  end

  it 'keeps nothing when the conversation is deleted meanwhile', :aggregate_failures do
    file_request
    stub_request(:get, file_url).to_return do
      call.update!(conversation: nil)
      { status: 200, body: audio }
    end
    described_class.perform_now(call.id, 'recording')

    expect(call.reload.recording).not_to be_attached
    expect(ActiveStorage::Blob.where(filename: "call-#{call.id}.ogg")).to be_empty
  end

  it 'does nothing for a deleted call' do
    expect { described_class.perform_now(0, 'recording') }.not_to raise_error
  end

  it 'deletes the files with the conversation and keeps the call for the reports', :aggregate_failures do
    described_class.perform_now(call.id, 'recording')
    key = call.reload.recording.key
    perform_enqueued_jobs { conversation.reload.destroy! }

    expect(call.reload.capture_states).to be_empty
    expect(ActiveStorage::Attachment.where(record: call)).to be_empty
    expect(ActiveStorage::Blob.service.exist?(key)).to be(false)
  end

  it 'keeps nothing when the call itself is deleted meanwhile', :aggregate_failures do
    filename = "call-#{call.id}.ogg"
    stub_request(:get, file_url).to_return do
      WhatsappVoiceCall.where(id: call.id).delete_all
      { status: 200, body: audio }
    end

    expect { described_class.perform_now(call.id, 'recording') }.not_to have_enqueued_job(described_class)
    expect(ActiveStorage::Blob.where(filename: filename)).to be_empty
  end

  it 'does not bring back deleted files', :aggregate_failures do
    stub_request(:get, file_url).to_return do
      WhatsappVoiceCall.find(call.id).purge_captures!
      { status: 200, body: audio }
    end
    described_class.perform_now(call.id, 'recording')

    expect(call.reload.recording).not_to be_attached
    expect(ActiveStorage::Blob.where(filename: "call-#{call.id}.ogg")).to be_empty
    expect(call.expect_capture!('recording', { id: '222', sha256: sha256 })).to be(false)
  end
end
