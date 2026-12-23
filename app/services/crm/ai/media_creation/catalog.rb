# The image and video models of OpenRouter, for the picker of Imagens e vídeos
# of the AI agents and for what each model takes (shape, duration) and costs.
#   GET https://openrouter.ai/api/v1/images/models
#   GET https://openrouter.ai/api/v1/videos/models
#   https://openrouter.ai/docs/api/api-reference/video-generation/list-all-video-generation-models
#
# Public lists, read like the chat models (Crm::Ai::OpenrouterCatalog): kept for
# some hours, the last good list when OpenRouter does not answer.
#
# An image model has no price in the list (OpenRouter keeps it per provider):
# the real cost of each image comes with it and goes to Uso da IA. A video
# model has its price per second of video (pricing_skus, in US dollars).
class Crm::Ai::MediaCreation::Catalog
  URLS = { image: 'https://openrouter.ai/api/v1/images/models', video: 'https://openrouter.ai/api/v1/videos/models' }.freeze
  CACHE_KEYS = { image: 'crm_ai_media_catalog/image/v1', video: 'crm_ai_media_catalog/video/v1' }.freeze
  TTL = 6.hours
  FAILURE_TTL = 1.minute
  OPEN_TIMEOUT = 3
  READ_TIMEOUT = 5
  MAX_BYTES = 10.megabytes
  USER_AGENT = 'Chatwoot-AiModels/1.0'.freeze
  PRICE = /\A\d+(\.\d+)?\z/

  # shapes: the aspect ratios it takes, nil when the model does not say (it gets none).
  ImageModel = Data.define(:id, :name, :shapes, :output_format)

  # durations: the lengths it makes, in seconds; price_per_second: the cheapest
  # way, in USD; max_price_per_second: the most expensive (with audio, 4K), for the budget.
  VideoModel = Data.define(:id, :name, :shapes, :durations, :price_per_second, :max_price_per_second) do
    def to_h
      super.merge(price_per_second: price_per_second&.to_f, max_price_per_second: max_price_per_second&.to_f)
    end

    # The shortest video it makes, the cheapest one.
    def seconds
      durations.min
    end
  end

  class << self
    def images
      rows(:image).map { |row| ImageModel.new(**row) }
    end

    def videos
      rows(:video).map { |row| VideoModel.new(**row) }
    end

    def image(id)
      images.find { |model| model.id == id.to_s }
    end

    def video(id)
      videos.find { |model| model.id == id.to_s }
    end

    private

    def rows(kind)
      cached = Rails.cache.read(CACHE_KEYS[kind])
      return cached if cached

      list = fetch(kind)
      Rails.cache.write(CACHE_KEYS[kind], list, expires_in: list.any? ? TTL : FAILURE_TTL)
      list
    end

    def fetch(kind)
      list = parse(kind, download(URLS[kind]))
      raise JSON::ParserError, 'no models' if list.empty?

      Rails.cache.write("#{CACHE_KEYS[kind]}/last_good", list)
      list
    rescue StandardError => e
      Rails.logger.warn("OpenRouter #{kind} models list unavailable: #{e.class}")
      Rails.cache.read("#{CACHE_KEYS[kind]}/last_good") || []
    end

    def download(url)
      uri = URI(url)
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

    def parse(kind, body)
      data = JSON.parse(body.to_s)
      items = Array(data.is_a?(Hash) ? data['data'] : nil).select { |item| valid?(item) }
      kind == :image ? items.map { |item| image_row(item) } : items.filter_map { |item| video_row(item) }
    end

    def valid?(item)
      item.is_a?(Hash) && item['id'].to_s.match?(Crm::Ai::AccountProvider::OPENROUTER_MODEL_FORMAT)
    end

    def name_of(item)
      item['name'].to_s.first(120).presence || item['id']
    end

    def image_row(item)
      parameters = Array(item['supported_parameters']).map(&:to_s)
      { id: item['id'], name: name_of(item), shapes: parameters.include?('aspect_ratio') ? Crm::Ai::MediaCreation::SHAPES.keys : nil,
        output_format: parameters.include?('output_format') }
    end

    # Only models that make a video from a text, with a length we can choose and a price per second.
    def video_row(item)
      durations = Array(item['supported_durations']).map(&:to_i).select(&:positive?).uniq.sort
      prices = per_second_prices(item['pricing_skus'])
      return if durations.empty? || prices.empty?
      return unless Array(item['supported_tasks']).empty? || Array(item['supported_tasks']).include?('generate')

      { id: item['id'], name: name_of(item), shapes: shapes_of(item['supported_aspect_ratios']), durations: durations,
        price_per_second: prices.min, max_price_per_second: prices.max }
    end

    def shapes_of(ratios)
      ratios = Array(ratios).map(&:to_s)
      return nil if ratios.empty?

      Crm::Ai::MediaCreation::SHAPES.select { |_shape, ratio| ratios.include?(ratio) }.keys
    end

    # pricing_skus: { "duration_seconds_with_audio" => "0.40", ... }, strings in USD per second.
    def per_second_prices(skus)
      return [] unless skus.is_a?(Hash)

      skus.filter_map { |key, value| BigDecimal(value.to_s) if key.to_s.start_with?('duration_seconds') && value.to_s.match?(PRICE) }
    end
  end
end
