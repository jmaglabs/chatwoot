require 'rails_helper'

describe Whatsapp::VoiceCalls::ApiClient do
  let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:client) { described_class.new(channel) }
  let(:calls_url) { "https://graph.facebook.com/v23.0/#{channel.provider_config['phone_number_id']}/calls" }
  let(:announced) { { 'status' => 'ENABLED', 'purpose' => 'melhorar o atendimento', 'announcement_language' => 'pt' } }
  let(:bodies) { [] }

  def capture!(record:, transcribe:)
    channel.update_voice_call_capture!(record: record, transcribe: transcribe, purpose: 'melhorar o atendimento', language: 'pt')
  end

  def dial_and_answer
    client.connect('5511999990000', 'v=0 offer', callback_data: 'chatwoot-call-1')
    client.accept('wacid.FICTICIO', 'v=0 answer')
  end

  before do
    stub_request(:post, calls_url).to_return do |request|
      bodies << JSON.parse(request.body)
      { status: 200, body: { success: true, calls: [{ id: 'wacid.FICTICIO' }] }.to_json, headers: { 'Content-Type' => 'application/json' } }
    end
  end

  it 'sends nothing about recording or transcription while both are off' do
    dial_and_answer
    expect(bodies.flat_map(&:keys)).not_to include('recording', 'transcription')
  end

  it 'asks only for what is on, in calls made and received', :aggregate_failures do
    capture!(record: true, transcribe: false)
    dial_and_answer
    expect(bodies.pluck('action')).to eq(%w[connect accept])
    expect(bodies).to all(include('recording' => announced))
    expect(bodies.flat_map(&:keys)).not_to include('transcription')

    bodies.clear
    capture!(record: false, transcribe: true)
    dial_and_answer
    expect(bodies).to all(include('transcription' => announced))
    expect(bodies.flat_map(&:keys)).not_to include('recording')
  end

  it 'asks for both with the same purpose and language' do
    capture!(record: true, transcribe: true)
    dial_and_answer
    expect(bodies).to all(include('recording' => announced, 'transcription' => announced))
  end

  [Errno::EHOSTUNREACH, Errno::ENETUNREACH, EOFError, SocketError, Net::ReadTimeout].each do |error|
    it "reports #{error} as Meta unreachable" do
      stub_request(:post, calls_url).to_raise(error)
      expect { client.terminate('wacid.FICTICIO') }.to raise_error(described_class::Error) { |raised| expect(raised.code).to eq('network') }
    end
  end
end
