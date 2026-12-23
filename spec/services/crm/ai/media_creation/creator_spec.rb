# frozen_string_literal: true

require 'rails_helper'

# OpenRouter is faked with WebMock: invented models, a fictional key, no paid call.
RSpec.describe Crm::Ai::MediaCreation::Creator do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:agent) do
    create(:crm_ai_agent, account: account, media_creation: 'images_and_videos', image_model: 'acme/pintor', video_model: 'acme/filme')
  end
  let(:png) { "\x89PNG\r\n\x1A\n#{'a' * 40}".b }
  let(:image_model) do
    Crm::Ai::MediaCreation::Catalog::ImageModel.new(id: 'acme/pintor', name: 'Pintor', shapes: %w[square landscape], output_format: true)
  end
  let(:video_model) do
    Crm::Ai::MediaCreation::Catalog::VideoModel.new(id: 'acme/filme', name: 'Filme', shapes: %w[portrait], durations: [4, 8],
                                                    price_per_second: BigDecimal('0.2'), max_price_per_second: BigDecimal('0.4'))
  end

  around do |example|
    WebMock.disable_net_connect!
    example.run
  ensure
    WebMock.disable_net_connect!(allow_localhost: true)
  end

  before do
    create(:crm_ai_setting, :active, account: account)
    create(:crm_ai_voice_key, account: account, provider: 'openrouter', api_key: 'fixture-openrouter-key')
    allow(Crm::Ai::MediaCreation::Catalog).to receive(:image).with('acme/pintor').and_return(image_model)
    allow(Crm::Ai::MediaCreation::Catalog).to receive(:video).with('acme/filme').and_return(video_model)
  end

  def creator(kind)
    described_class.new(agent: agent, conversation: conversation, kind: kind)
  end

  def stub_image(status: 200, body: nil)
    body ||= { data: [{ b64_json: Base64.strict_encode64(png), media_type: 'image/png' }], usage: { cost: 0.04 } }
    stub_request(:post, 'https://openrouter.ai/api/v1/images').to_return(status: status, body: body.to_json)
  end

  describe '#image' do
    it 'creates the image with the key and the model of the agent, and records its real cost in Uso da IA' do
      request = stub_image.with(headers: { 'Authorization' => 'Bearer fixture-openrouter-key' },
                                body: { model: 'acme/pintor', prompt: 'uma bicicleta vermelha', response_format: 'b64_json', n: 1,
                                        aspect_ratio: '16:9', output_format: 'png' }.to_json)

      outcome = creator(:image).image('uma bicicleta vermelha', shape: 'landscape')

      expect(request).to have_been_requested.once
      expect(outcome).to be_ok
      expect(outcome.blob).to have_attributes(content_type: 'image/png', filename: ActiveStorage::Filename.new('imagem.png'))
      expect(outcome.blob.download).to eq(png)
      expect(outcome.usage).to have_attributes(feature: 'image_creation', status: 'ok', provider: 'openrouter', model: 'acme/pintor',
                                               source_type: 'CrmAiAgent', source_id: agent.id, conversation_id: conversation.id,
                                               input_tokens: 0, output_tokens: 0)
      expect(outcome.usage.cost_cents).to eq(4)
    end

    it 'leaves out a shape the model does not take' do
      request = stub_image.with { |req| !JSON.parse(req.body).key?('aspect_ratio') }

      expect(creator(:image).image('um gato', shape: 'portrait')).to be_ok
      expect(request).to have_been_requested.once
    end

    it 'records a refusal of OpenRouter without cost and never raises' do
      stub_image(status: 402, body: { error: { message: 'no credits' } })

      outcome = creator(:image).image('um gato')

      expect(outcome).to have_attributes(ok?: false, code: 'media_no_credits', blob: nil)
      expect(outcome.usage).to have_attributes(status: 'error', error_code: 'media_no_credits', cost_cents: 0)
    end

    it 'does not keep a file that cannot go to WhatsApp, but keeps the cost that was charged' do
      stub_image(body: { data: [{ b64_json: Base64.strict_encode64('GIF89a'), media_type: 'image/gif' }], usage: { cost: 0.04 } })

      outcome = creator(:image).image('um gato')

      expect(outcome).to have_attributes(ok?: false, code: 'media_image_format', blob: nil)
      expect(outcome.usage).to have_attributes(status: 'error', error_code: 'media_image_format', cost_cents: 4)
    end

    it 'makes no call without the OpenRouter key turned on, nor when the AI is blocked for the contact' do
      CrmAiVoiceKey.find_by(account_id: account.id, provider: 'openrouter').update!(enabled: false)
      expect(creator(:image).image('um gato')).to have_attributes(ok?: false, code: 'provider_missing')

      CrmAiVoiceKey.find_by(account_id: account.id, provider: 'openrouter').update!(enabled: true)
      allow(Crm::AiAgents).to receive(:contact_ai_blocked?).with(conversation).and_return(true)
      expect(creator(:image).image('um gato')).to have_attributes(ok?: false, code: 'contact_ai_blocked', usage: nil)
      expect(a_request(:post, /openrouter\.ai/)).not_to have_been_made
    end
  end

  describe '#submit_video' do
    it 'asks for the shortest video and holds the most expensive price of it in the budget while it is made' do
      request = stub_request(:post, 'https://openrouter.ai/api/v1/videos')
                .with(headers: { 'Authorization' => 'Bearer fixture-openrouter-key' },
                      body: { model: 'acme/filme', prompt: 'um pôr do sol', duration: 4, aspect_ratio: '9:16' }.to_json)
                .to_return(status: 202, body: { id: 'job-123', polling_url: 'https://openrouter.ai/api/v1/videos/job-123',
                                                status: 'pending' }.to_json)

      outcome = creator(:video).submit_video('um pôr do sol', shape: 'portrait')

      expect(request).to have_been_requested.once
      expect(outcome).to have_attributes(ok?: true, job_id: 'job-123')
      expect(outcome.usage).to have_attributes(feature: 'video_creation', status: 'pending', provider: 'openrouter', model: 'acme/filme')
      expect(outcome.usage.cost_cents).to eq(160)
    end

    it 'does not ask when the estimate passes the monthly budget, nor for a model that left the list' do
      CrmAiSetting.for(account).update!(monthly_budget_cents: 100)
      expect(creator(:video).submit_video('um pôr do sol')).to have_attributes(ok?: false, code: 'over_budget')

      allow(Crm::Ai::MediaCreation::Catalog).to receive(:video).with('acme/filme').and_return(nil)
      outcome = creator(:video).submit_video('um pôr do sol')
      expect(outcome).to have_attributes(ok?: false, code: 'video_model_unavailable')
      expect(outcome.usage).to have_attributes(status: 'error', cost_cents: 0)
      expect(a_request(:post, /openrouter\.ai/)).not_to have_been_made
    end

    it 'never follows a job id that is not one' do
      stub_request(:post, 'https://openrouter.ai/api/v1/videos').to_return(status: 202, body: { id: '../../keys', status: 'pending' }.to_json)

      outcome = creator(:video).submit_video('um pôr do sol')

      expect(outcome).to have_attributes(ok?: false, code: 'media_bad_answer')
      expect(outcome.usage).to have_attributes(status: 'error', cost_cents: 0)
    end
  end
end
