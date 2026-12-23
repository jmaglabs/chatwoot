# frozen_string_literal: true

require 'rails_helper'

# Every voice service is faked over HTTP (WebMock): no real key, no paid call.
RSpec.describe Crm::Ai::Voice::Speaker do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:agent) { create(:crm_ai_agent, account: account, voice_reply: 'always', voice_provider: 'elevenlabs', voice_id: 'voz123') }
  let(:ogg) { "OggS\x00\x02#{'a' * 40}".b }
  let(:eleven_url) { %r{\Ahttps://api\.elevenlabs\.io/v1/text-to-speech/voz123\?output_format=opus_48000_64\z} }

  before { create(:crm_ai_setting, :active, account: account) }

  around do |example|
    WebMock.disable_net_connect!
    example.run
  ensure
    WebMock.disable_net_connect!(allow_localhost: true)
  end

  def speak(text = 'Olá, tudo bem?', **)
    described_class.new(account: account, agent: agent, **).call(text)
  end

  it 'reads with ElevenLabs and records the characters and the cost in Uso da IA' do
    create(:crm_ai_voice_key, account: account)
    request = stub_request(:post, eleven_url)
              .with(headers: { 'xi-api-key' => 'fixture-voice-key' },
                    body: hash_including('text' => 'Olá, tudo bem?', 'model_id' => 'eleven_multilingual_v2',
                                         'voice_settings' => hash_including('speed' => 1.0)))
              .to_return(status: 200, body: ogg)

    result = speak

    expect(request).to have_been_requested.once
    expect(result).to have_attributes(ok?: true, audio: ogg, content_type: 'audio/ogg', voice_note?: true, filename: 'resposta.ogg')
    expect(result.usage).to have_attributes(feature: 'voice_reply', status: 'ok', provider: 'elevenlabs', model: 'eleven_multilingual_v2',
                                            input_tokens: 14, output_tokens: 0, source_type: 'CrmAiAgent', source_id: agent.id)
    expect(result.usage.cost_cents).to be_within(0.0001).of(14 * 80.0 / 1_000_000 * 100)
  end

  it 'reads with Inworld, its audio in Base64, with the speed of the agent' do
    create(:crm_ai_voice_key, account: account, provider: 'inworld', api_key: 'fixture-inworld-key')
    agent.update!(voice_provider: 'inworld', voice_id: 'voz-ficticia', voice_speed: 1.1)
    stub_request(:post, 'https://api.inworld.ai/tts/v1/voice')
      .with(headers: { 'Authorization' => 'Basic fixture-inworld-key' },
            body: hash_including('text' => 'Olá, tudo bem?', 'voiceId' => 'voz-ficticia', 'modelId' => 'inworld-tts-2', 'language' => 'pt-BR',
                                 'audioConfig' => { 'audioEncoding' => 'OGG_OPUS', 'speakingRate' => 1.1 }))
      .to_return(status: 200, body: { audioContent: Base64.strict_encode64(ogg), usage: { processedCharactersCount: 14 } }.to_json)

    result = speak

    expect(result).to have_attributes(ok?: true, audio: ogg, content_type: 'audio/ogg')
    expect(result.usage).to have_attributes(provider: 'inworld', model: 'inworld-tts-2', input_tokens: 14)
    expect(result.usage.cost_cents).to be_within(0.0001).of(14 * 20.0 / 1_000_000 * 100)
  end

  it 'reads with Deepgram, its voice as the model of the call' do
    create(:crm_ai_voice_key, account: account, provider: 'deepgram', api_key: 'fixture-deepgram-key')
    agent.update!(voice_provider: 'deepgram', voice_id: nil, voice_speed: 0.9)
    stub_request(:post, 'https://api.deepgram.com/v2/speak?model=flux-bianca-pt&encoding=opus&container=ogg&speed=0.9')
      .with(headers: { 'Authorization' => 'Token fixture-deepgram-key' }, body: { text: 'Olá, tudo bem?' }.to_json)
      .to_return(status: 200, body: ogg)

    result = speak

    expect(result).to have_attributes(ok?: true, content_type: 'audio/ogg')
    expect(result.usage).to have_attributes(provider: 'deepgram', model: 'flux-tts', input_tokens: 14)
    expect(result.usage.cost_cents).to be_within(0.0001).of(14 * 45.0 / 1_000_000 * 100)
  end

  it 'reads with the ElevenLabs voices of OpenRouter in MP3, priced by the model of the voice' do
    create(:crm_ai_voice_key, account: account, provider: 'openrouter', api_key: 'fixture-openrouter-voice-key')
    agent.update!(voice_provider: 'openrouter', voice_id: 'eleven-v3--sarah', voice_speed: 0.9)
    mp3 = "ID3#{'a' * 40}".b
    stub_request(:post, 'https://openrouter.ai/api/v1/audio/speech')
      .with(headers: { 'Authorization' => 'Bearer fixture-openrouter-voice-key' },
            body: { model: 'elevenlabs/eleven-v3', input: 'Olá, tudo bem?', voice: 'sarah', response_format: 'mp3', speed: 0.9 }.to_json)
      .to_return(status: 200, body: mp3)

    result = speak

    expect(result).to have_attributes(ok?: true, audio: mp3, content_type: 'audio/mpeg', voice_note?: false, filename: 'resposta.mp3')
    expect(result.usage).to have_attributes(provider: 'openrouter', model: 'elevenlabs/eleven-v3', input_tokens: 14)
    expect(result.usage.cost_cents).to be_within(0.0001).of(14 * 80.0 / 1_000_000 * 100)
  end

  it 'is blocked without a key of the voice service and calls nothing' do
    result = speak

    expect(result).not_to be_ok
    expect(result.problem.to_s).to eq('provider_missing')
    expect(result.usage).to have_attributes(provider: 'elevenlabs', cost_cents: 0)
    expect(a_request(:any, /elevenlabs/)).not_to have_been_made
  end

  it 'is blocked with the AI of the account off' do
    create(:crm_ai_voice_key, account: account)
    CrmAiSetting.for(account).update!(enabled: false)

    expect(speak.problem.to_s).to eq('disabled')
  end

  it 'records an error of the service at no cost, with its code' do
    create(:crm_ai_voice_key, account: account)
    stub_request(:post, eleven_url).to_return(status: 401, body: { detail: { status: 'quota_exceeded' } }.to_json)

    result = speak

    expect(result).to have_attributes(ok?: false, problem: 'voice_no_credits')
    expect(result.usage).to have_attributes(status: 'error', error_code: 'voice_no_credits', cost_cents: 0)
  end

  it 'refuses an answer that is not audio' do
    create(:crm_ai_voice_key, account: account)
    stub_request(:post, eleven_url).to_return(status: 200, body: '<html>oops</html>')

    expect(speak.problem).to eq('voice_audio_format')
  end

  it 'gives a timeout of the service its own code' do
    create(:crm_ai_voice_key, account: account)
    stub_request(:post, eleven_url).to_timeout

    expect(speak.problem).to eq('voice_timeout')
  end

  it 'uses the voice of the sample instead of the agent' do
    create(:crm_ai_voice_key, account: account)
    request = stub_request(:post, %r{/v1/text-to-speech/outra}).to_return(status: 200, body: "ID3#{'b' * 20}")

    result = speak(feature: 'voice_sample', voice: { provider: 'elevenlabs', voice_id: 'outra', speed: 0.9 })

    expect(request).to have_been_requested
    expect(result).to have_attributes(content_type: 'audio/mpeg', voice_note?: false, filename: 'resposta.mp3')
    expect(result.usage.feature).to eq('voice_sample')
  end
end
