require 'rails_helper'

# With the transcriber faked: no provider is called.
RSpec.describe Crm::Ai::CallText do
  include_context 'with Twilio voice encryption'

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:conversation) { create(:conversation, account: account) }
  let(:transcriber) { instance_double(Crm::Ai::Transcriber) }
  let(:audio) { file_fixture('audio/tone.ogg').binread }

  before { allow(Crm::Ai::Transcriber).to receive(:new).and_return(transcriber) }

  def whatsapp_call(**details)
    WhatsappVoiceCall.create!(account: account, inbox: conversation.inbox, conversation: conversation, status: 'completed',
                              provider_call_id: "wacid.#{SecureRandom.hex(4)}", details: details.deep_stringify_keys)
  end

  def recorded_call
    whatsapp_call(recording: { status: 'ready' }).tap do |call|
      call.recording.attach(io: StringIO.new(audio), filename: 'call.ogg', content_type: 'audio/ogg', identify: false)
    end
  end

  # A phone call with one recording per attendant.
  def phone_call(parts: 0, **attributes)
    sids = Array.new(parts) { "RE#{SecureRandom.hex(16)}" }
    inbox = create(:channel_twilio_voice, account: account).inbox
    talk = create(:conversation, account: account, inbox: inbox)
    details = { 'recording_sids' => sids }.merge(attributes.delete(:details) || {})
    call = create(:twilio_voice_call, inbox: inbox, conversation: talk, status: 'completed', recording_sid: sids.first, details: details,
                                      **attributes)
    sids.each { |sid| call.recordings.attach(io: StringIO.new(audio), filename: "#{sid}.mp3", content_type: 'audio/mpeg', identify: false) }
    call
  end

  def heard(text)
    Crm::Ai::Result.success(content: text, usage: nil)
  end

  it 'transcribes the recording once, with the main AI of the account, and keeps the text in the call' do
    call = recorded_call
    allow(transcriber).to receive(:call).and_return(heard('Bom dia. Quero saber do meu pedido.'))
    text = described_class.new(call)

    expect(text).to have_attributes(lines: [], recorded?: true)
    expect(text.transcribe).to be_nil
    expect(text.lines).to eq([described_class::NO_SPEAKERS, 'Bom dia. Quero saber do meu pedido.'])
    again = described_class.new(WhatsappVoiceCall.find(call.id))
    expect(again.transcribe).to be_nil
    expect(again.lines).to eq(text.lines)

    expect(transcriber).to have_received(:call).once
    expect(Crm::Ai::Transcriber).to have_received(:new)
      .with(account: account, source: call, conversation: conversation, provider: an_instance_of(Crm::Ai::AccountProvider))
  end

  it 'uses the transcript of WhatsApp, for free, when there is one' do
    call = recorded_call
    call.update!(details: call.details.merge('transcript' => { 'status' => 'ready' }))
    segments = [{ speaker: 'Customer', start: 1, text: 'Oi' }, { speaker: 'Business', start: 3, text: 'Bom dia' }]
    call.transcript.attach(io: StringIO.new({ transcript: { segments: segments } }.to_json), filename: 'call.json',
                           content_type: 'application/json', identify: false)

    expect(described_class.new(call).lines).to eq(['0:01 Customer: Oi', '0:03 Human agent: Bom dia'])
  end

  it 'falls back to the recording when the transcript cannot be read' do
    call = recorded_call
    call.update!(details: call.details.merge('transcript' => { 'status' => 'ready' }))

    expect(described_class.new(call)).to have_attributes(lines: [], recorded?: true)
  end

  it 'takes up a transferred phone call at the part that failed, without paying for the first one again' do
    call = phone_call(parts: 2, agent: create(:user, account: account))
    failure = Crm::Ai::Result.failure('provider_error', usage: nil)
    allow(transcriber).to receive(:call).and_return(heard('Parte um.'), failure, heard('Parte dois.'))

    expect(described_class.new(call).transcribe).to eq(failure)
    half = described_class.new(TwilioVoiceCall.find(call.id))
    expect(half.lines).to be_empty
    expect(half.transcribe).to be_nil

    expect(half.lines).to eq([described_class::NO_SPEAKERS, 'Parte um.', 'Parte dois.'])
    expect(transcriber).to have_received(:call).exactly(3).times
  end

  it 'has no text, and nothing to ask again, for a recording where nobody speaks' do
    call = recorded_call
    allow(transcriber).to receive(:call).and_return(heard(''))
    text = described_class.new(call)

    2.times { text.transcribe }

    expect(text.lines).to be_empty
    expect(transcriber).to have_received(:call).once
  end

  it 'leaves out the recording of a phone call nobody took' do
    expect(described_class.new(phone_call(parts: 1))).to have_attributes(lines: [], recorded?: false)
  end

  it 'reads the note of a phone call the AI answered' do
    call = phone_call(details: { 'ai' => { 'started_at' => 1, 'agent_id' => 1 } })
    create(:message, account: account, inbox: call.inbox, conversation: call.conversation, private: true, message_type: :outgoing,
                     source_id: "#{TwilioVoice::Ai::Finisher::NOTE_SOURCE_PREFIX}#{call.id}",
                     content: "📞 Ligação\n\nResumo: Pedido atrasado.\n\nIA: Bom dia!\nCliente: Oi, sou eu.")

    expect(described_class.new(call).lines).to eq(['AI agent: Bom dia!', 'Customer: Oi, sou eu.'])
  end

  it 'keeps a very long call within the size the audit reads, and says it was cut' do
    call = recorded_call
    allow(transcriber).to receive(:call).and_return(heard('Uma frase de teste com algum tamanho. ' * 2_000))
    text = described_class.new(call)
    text.transcribe

    expect(text.lines.sum(&:length)).to be <= described_class::MAX_CHARS + described_class::CUT.length
    expect(text.lines.map(&:length).max).to be <= described_class::LINE_CHARS
    expect(text.lines.last).to eq(described_class::CUT)
  end

  it 'keeps nothing of a call whose recording was deleted during the transcription' do
    call = recorded_call
    allow(transcriber).to receive(:call) do
      WhatsappVoiceCall.find(call.id).purge_captures!
      heard('Bom dia.')
    end

    described_class.new(call).transcribe

    expect(call.reload.details.to_json).not_to include('Bom dia.')
  end

  it 'deletes the text with the recording, in both kinds of call' do
    kept = { described_class::KEY => { 'parts' => { 'recording' => 'Bom dia.' } } }
    whatsapp = whatsapp_call(**kept.symbolize_keys)
    phone = phone_call(details: kept)

    whatsapp.purge_captures!
    phone.purge_recordings!

    expect([whatsapp, phone].map { |call| call.reload.details.keys }.flatten).not_to include(described_class::KEY)
  end
end
