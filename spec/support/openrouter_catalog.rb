# The public list of OpenRouter models (Crm::Ai::OpenrouterCatalog), faked with
# WebMock: invented models and prices, no call leaves the test.
module OpenrouterCatalogHelpers
  OPENROUTER_MODELS_URL = 'https://openrouter.ai/api/v1/models'.freeze

  OPENROUTER_MODEL_DEFAULTS = { prompt: '0.0000001', completion: '0.0000005', inputs: %w[text image], outputs: %w[text],
                                parameters: %w[tools temperature], efforts: nil, mandatory: false,
                                endpoints: ['/api/v1/chat/completions'] }.freeze

  # One item of GET /api/v1/models. Prices are USD per token, as OpenRouter sends them.
  def openrouter_model(id, **options)
    item = OPENROUTER_MODEL_DEFAULTS.merge(options)
    reasoning = item[:efforts] && { 'supported_efforts' => item[:efforts], 'mandatory' => item[:mandatory] }
    { 'id' => id, 'name' => "Fixture: #{id}", 'context_length' => 128_000, 'endpoints' => item[:endpoints],
      'architecture' => { 'input_modalities' => item[:inputs], 'output_modalities' => item[:outputs] },
      'pricing' => { 'prompt' => item[:prompt], 'completion' => item[:completion] },
      'supported_parameters' => item[:parameters] + (item[:efforts] ? ['reasoning'] : []), 'reasoning' => reasoning }.compact
  end

  def stub_openrouter_models(*models, status: 200)
    stub_request(:get, OPENROUTER_MODELS_URL).to_return(status: status, body: { data: models }.to_json,
                                                        headers: { 'Content-Type' => 'application/json' })
  end
end

RSpec.configure { |config| config.include OpenrouterCatalogHelpers }
