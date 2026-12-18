require 'rails_helper'

describe Whatsapp::VoiceCalls::Transcript do
  subject(:transcript) { described_class.new(call) }

  let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:call) do
    WhatsappVoiceCall.create!(account: channel.account, inbox: channel.inbox, provider_call_id: 'wacid.FICTICIO').tap do |record|
      record.transcript.attach(io: StringIO.new(document.to_json), filename: 'call.json', content_type: 'application/json', identify: false)
    end
  end

  context 'with the document of Meta' do
    let(:document) do
      { metadata: { audio: { duration: 70 } },
        transcript: { language: 'pt', text: '[Business] Bom dia [Customer] <b>Oi</b>',
                      segments: [{ speaker: 'Business', channel: 0, start: 1.16, end: 2, text: 'Bom dia', words: [] },
                                 { channel: 1, start: 65.4, end: 66, text: ' <b>Oi</b> ' }, { speaker: 'Customer', start: 67, text: '' }] } }
    end

    it 'keeps who spoke, when and what' do
      expect(transcript.payload).to eq(
        language: 'pt', segments: [{ start: 1.16, speaker: 'agent', text: 'Bom dia' }, { start: 65.4, speaker: 'contact', text: '<b>Oi</b>' }]
      )
    end

    it 'writes the text file of the data export' do
      expect(transcript.to_text('agent' => 'Bia', 'contact' => 'Ana')).to eq("0:01 Bia: Bom dia\n1:05 Ana: <b>Oi</b>")
    end
  end

  context 'when only the whole text came' do
    let(:document) { { transcript: { text: '[Business] Bom dia', segments: [] } } }

    it { expect(transcript.segments).to eq([{ start: 0.0, speaker: nil, text: '[Business] Bom dia' }]) }
  end

  [{ transcript: { text: '', segments: [] } }, {}, []].each do |empty|
    context "when nothing was recognised (#{empty.to_json})" do
      let(:document) { empty }

      it { expect(transcript.payload).to eq(language: nil, segments: []) }
    end
  end
end
