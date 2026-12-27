# frozen_string_literal: true

require 'rails_helper'

# With the provider faked over HTTP (no paid call).
RSpec.describe Crm::Ai::Transcriber do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:provider) { 'openai' }
  let(:model) { 'gpt-6-luna' }
  let(:agent) { create(:crm_ai_agent, account: account, provider: provider, model: model) }
  let(:audio) { Crm::Ai::AudioFile.new(file_fixture('audio/tone.ogg').binread) }
  let(:openai_url) { 'https://api.openai.com/v1/audio/transcriptions' }
  let(:bodies) { [] }

  before do
    # OpenRouter's one key is kept with the voice keys.
    if provider == 'openrouter'
      create(:crm_ai_voice_key, account: account, provider: provider, api_key: 'fixture-openrouter-key')
    else
      create(:crm_ai_provider_key, account: account, provider: provider)
    end
    create(:crm_ai_setting, :active, account: account)
  end

  around do |example|
    WebMock.disable_net_connect!
    example.run
  ensure
    WebMock.disable_net_connect!(allow_localhost: true)
  end

  def stub_answer(url, body, status: 200)
    stub_request(:post, url).with { |request| bodies << request.body.to_s.b }
                            .to_return(status: status, body: body.to_json, headers: { 'Content-Type' => 'application/json' })
  end

  def transcribe(file = audio, **)
    described_class.new(account: account, agent: agent, **).call(file)
  end

  it 'transcribes with OpenAI, charged per minute, with the languages of the account as a hint' do
    stub_answer(openai_url, { text: ' Quero um orçamento. ', usage: { type: 'duration', seconds: 2 } })

    result = transcribe

    expect(result).to have_attributes(ok?: true, content: 'Quero um orçamento.')
    expect(result.usage).to have_attributes(feature: 'audio_transcription', status: 'ok', provider: 'openai', model: 'gpt-transcribe',
                                            source_type: 'CrmAiAgent', source_id: agent.id)
    expect(result.usage.cost_cents).to be_within(0.002).of(0.015)
    expect(bodies.sole).to include('gpt-transcribe', 'name="languages[]"', '.ogg"', audio.bytes)
    expect(bodies.sole.scan(/name="languages\[\]"\r\n\r\n(\w+)/).flatten).to eq(%w[pt es en])
  end

  it 'gives no hint for an account in another language' do
    account.update!(locale: 'fr')
    stub_answer(openai_url, { text: 'Bonjour' })

    expect(transcribe).to be_ok
    expect(bodies.sole).not_to include('languages')
  end

  it 'records an error of the provider at no cost' do
    stub_answer(openai_url, { error: { message: 'nope' } }, status: 401)

    result = transcribe

    expect(result).to have_attributes(ok?: false, error_code: be_present)
    expect(CrmAiUsage.sole).to have_attributes(status: 'error', cost_cents: 0)
  end

  it 'tries the reserve of the account when the provider fails' do
    gemini = create(:crm_ai_provider_key, account: account, provider: 'gemini')
    CrmAiSetting.for(account).update!(ai_chain: [{ provider: 'gemini', key_id: gemini.id, model: 'gemini-2.5-flash' }])
    stub_answer(openai_url, { error: { message: 'nope' } }, status: 401)
    stub_answer(%r{\Ahttps://generativelanguage\.googleapis\.com/}, { candidates: [{ content: { role: 'model', parts: [{ text: 'Oi' }] } }] })

    expect(transcribe).to have_attributes(ok?: true, content: 'Oi')
    expect(CrmAiUsage.order(:id).pluck(:provider, :status)).to eq([%w[openai error], %w[gemini ok]])
  end

  it 'never calls the provider past the monthly limit' do
    CrmAiSetting.for(account).update!(monthly_budget_cents: 1)
    create(:crm_ai_usage, account: account, cost_cents: 1)

    expect(transcribe).to have_attributes(ok?: false, blocked_reason: :over_budget)
    expect(a_request(:any, //)).not_to have_been_made
  end

  it 'says that OpenAI does not take this format' do
    file = Crm::Ai::AudioFile.new(file_fixture('audio/tone.aac').binread)

    expect { transcribe(file) }.to raise_error(Crm::Ai::MediaError, 'audio_format')
  end

  context 'with Gemini' do
    let(:provider) { 'gemini' }
    let(:model) { 'gemini-2.5-flash' }
    let(:gemini_url) { %r{\Ahttps://generativelanguage\.googleapis\.com/.*gemini-2\.5-flash:generateContent} }

    def answer(text)
      { candidates: [{ content: { role: 'model', parts: [{ text: text }] }, finishReason: 'STOP' }],
        usageMetadata: { promptTokenCount: 100, candidatesTokenCount: 10, totalTokenCount: 110 } }
    end

    it 'uses the model of the agent, with the price it has for audio' do
      stub_answer(gemini_url, answer('Quero um orçamento.'))

      result = transcribe(feature: 'test')

      expect(result).to have_attributes(ok?: true, content: 'Quero um orçamento.')
      expect(result.usage).to have_attributes(feature: 'test', model: 'gemini-2.5-flash', input_tokens: 100, output_tokens: 10)
      expect(result.usage.cost_cents).to be_within(0.0001).of(0.0125)
      expect(bodies.sole).to include(Base64.strict_encode64(audio.bytes).first(60), 'word by word')
    end

    it 'gives an empty text when nobody speaks' do
      stub_answer(gemini_url, answer("[No speech]\n"))

      expect(transcribe).to have_attributes(ok?: true, content: '')
    end
  end

  context 'with OpenRouter' do
    let(:provider) { 'openrouter' }
    let(:model) { 'acme/luna-mini' }
    let(:openrouter_url) { 'https://openrouter.ai/api/v1/audio/transcriptions' }

    before { stub_openrouter_models(openrouter_model('acme/luna-mini')) }

    it 'transcribes with the OpenAI model through OpenRouter, charged per minute, with no prompt' do
      stub_answer(openrouter_url, { text: ' Quero um orçamento. ', usage: { seconds: 2 } })

      result = transcribe

      expect(result).to have_attributes(ok?: true, content: 'Quero um orçamento.')
      expect(result.usage).to have_attributes(provider: 'openrouter', model: 'openai/gpt-transcribe', status: 'ok')
      expect(result.usage.cost_cents).to be_within(0.002).of(0.015)
      body = JSON.parse(bodies.sole)
      expect(body).to include('model' => 'openai/gpt-transcribe', 'input_audio' => include('data' => Base64.strict_encode64(audio.bytes)))
      expect(body.keys).not_to include('prompt', 'language')
      expect(a_request(:post, openrouter_url).with(headers: { 'Authorization' => 'Bearer fixture-openrouter-key' })).to have_been_made
    end

    it 'says that it does not take this format either' do
      file = Crm::Ai::AudioFile.new(file_fixture('audio/tone.aac').binread)

      expect { transcribe(file) }.to raise_error(Crm::Ai::MediaError, 'audio_format')
    end

    it 'stops when its key is turned off' do
      CrmAiVoiceKey.sole.update!(enabled: false)

      expect(transcribe).to have_attributes(ok?: false)
      expect(a_request(:post, openrouter_url)).not_to have_been_made
    end
  end

  context 'with Anthropic' do
    let(:provider) { 'anthropic' }
    let(:model) { 'claude-haiku-5-5' }

    it 'leaves the audio to the reserve of the account that takes it' do
      openai = create(:crm_ai_provider_key, account: account)
      CrmAiSetting.for(account).update!(ai_chain: [{ provider: 'openai', key_id: openai.id, model: 'gpt-6-luna' }])
      stub_answer(openai_url, { text: 'Quero um orçamento.' })

      expect(transcribe).to have_attributes(ok?: true, content: 'Quero um orçamento.')
      expect(CrmAiUsage.sole).to have_attributes(provider: 'openai', model: 'gpt-transcribe')
    end

    it 'takes no audio' do
      expect { transcribe }.to raise_error(Crm::Ai::MediaError, 'audio_not_accepted')
      expect(CrmAiUsage.count).to eq(0)
    end
  end
end
