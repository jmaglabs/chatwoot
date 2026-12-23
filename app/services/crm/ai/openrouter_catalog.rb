# The chat models of OpenRouter, with their prices, for the model picker of the
# AI agents and for the cost of every call (Crm::Ai::Pricing).
# https://openrouter.ai/docs/api/api-reference/models/list-all-models-and-their-properties
#
# The list is public (no key, costs nothing) and is kept for some hours. When
# OpenRouter does not answer, the last list read stays; without any, the list is
# empty for a minute and a model is priced as unknown (the most expensive tier).
#
# Only models that answer text in the chat API with a fixed price: routers with
# a variable price (negative in the list) and batch-only models stay out.
class Crm::Ai::OpenrouterCatalog
  URL = 'https://openrouter.ai/api/v1/models'.freeze
  CHAT_ENDPOINT = '/api/v1/chat/completions'.freeze
  CACHE_KEY = 'crm_ai_openrouter_catalog/v1'.freeze
  LAST_GOOD_KEY = 'crm_ai_openrouter_catalog/last_good/v1'.freeze
  TTL = 6.hours
  FAILURE_TTL = 1.minute
  OPEN_TIMEOUT = 3
  READ_TIMEOUT = 5
  MAX_BYTES = 20.megabytes
  USER_AGENT = 'Chatwoot-AiModels/1.0'.freeze
  PER_MILLION = 1_000_000

  # One model of the list. Prices in USD per 1M tokens.
  # reasoning: the model may reason; efforts: the lowest efforts it accepts (Crm::Ai::ModelOptions::EFFORTS);
  # mandatory: it cannot turn reasoning off.
  Model = Data.define(:id, :name, :input_price, :output_price, :context_length, :images, :audio, :tools, :temperature,
                      :reasoning, :efforts, :mandatory) do
    def to_h
      super.merge(input_price: input_price.to_f, output_price: output_price.to_f)
    end
  end

  class << self
    # [Model], in the order of OpenRouter (newest first). Reads the list when it is not kept.
    def models
      rows = Rails.cache.read(CACHE_KEY)
      return rows.map { |row| Model.new(**row) } if rows

      rows = fetch_rows
      Rails.cache.write(CACHE_KEY, rows, expires_in: rows.any? ? TTL : FAILURE_TTL)
      rows.map { |row| Model.new(**row) }
    end

    def find(id)
      models.find { |model| model.id == id.to_s }
    end

    def ids
      models.map(&:id)
    end

    private

    def fetch_rows
      rows = parse(download)
      raise JSON::ParserError, 'no models' if rows.empty?

      Rails.cache.write(LAST_GOOD_KEY, rows)
      rows
    rescue StandardError => e
      Rails.logger.warn("OpenRouter models list unavailable: #{e.class}")
      Rails.cache.read(LAST_GOOD_KEY) || []
    end

    def download
      uri = URI(URL)
      request = Net::HTTP::Get.new(uri)
      request['Accept'] = 'application/json'
      request['User-Agent'] = USER_AGENT
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT) do |http|
        http.request(request)
      end
      raise IOError, "status #{response.code}" unless response.code.to_i == 200
      raise IOError, 'too large' if response.body.to_s.bytesize > MAX_BYTES

      response.body
    end

    def parse(body)
      data = JSON.parse(body.to_s)
      Array(data.is_a?(Hash) ? data['data'] : nil).filter_map { |item| row(item) if chat_model?(item) }
    end

    def chat_model?(item)
      return false unless item.is_a?(Hash) && item['id'].to_s.match?(Crm::Ai::AccountProvider::OPENROUTER_MODEL_FORMAT)
      return false unless Array(item.dig('architecture', 'output_modalities')).include?('text')
      return false unless Array(item['endpoints']).include?(CHAT_ENDPOINT)

      price(item, 'prompt').to_d >= 0 && price(item, 'completion').to_d >= 0 && price(item, 'prompt').present?
    end

    def row(item)
      inputs = Array(item.dig('architecture', 'input_modalities'))
      parameters = Array(item['supported_parameters'])
      { id: item['id'], name: item['name'].to_s.first(120).presence || item['id'],
        input_price: per_million(price(item, 'prompt')), output_price: per_million(price(item, 'completion')),
        context_length: item['context_length'].to_i, images: inputs.include?('image'), audio: inputs.include?('audio'),
        tools: parameters.include?('tools'), temperature: parameters.include?('temperature'),
        reasoning: parameters.include?('reasoning'), efforts: efforts(item), mandatory: item.dig('reasoning', 'mandatory') == true }
    end

    def efforts(item)
      Crm::Ai::ModelOptions::EFFORTS & Array(item.dig('reasoning', 'supported_efforts')).map(&:to_s)
    end

    def price(item, kind)
      value = item.dig('pricing', kind)
      value.to_s if value.to_s.match?(/\A-?\d+(\.\d+)?(e-?\d+)?\z/i)
    end

    def per_million(value)
      (BigDecimal(value) * PER_MILLION).round(6)
    end
  end
end
