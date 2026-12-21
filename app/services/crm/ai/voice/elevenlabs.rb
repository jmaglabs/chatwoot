# ElevenLabs voices with the key of Configurações da IA > Vozes.
# https://elevenlabs.io/docs/api-reference/text-to-speech/convert
# https://elevenlabs.io/docs/api-reference/voices/search
class Crm::Ai::Voice::Elevenlabs < Crm::Ai::Voice::Provider
  BASE_URL = 'https://api.elevenlabs.io'.freeze
  MODEL = 'eleven_multilingual_v2'.freeze
  OUTPUT_FORMAT = 'opus_48000_64'.freeze
  PAGE_SIZE = 100
  MAX_PAGES = 3

  # No voice is the same for every account: the agent chooses one of the list.
  def self.default_voice
    nil
  end

  def self.model
    MODEL
  end

  def speak(text, voice:, speed:)
    raise Error, 'bad_answer' unless Crm::Ai::Voice::VOICE_ID_FORMAT.match?(voice.to_s)

    body = { text: text, model_id: MODEL, voice_settings: { stability: 0.5, similarity_boost: 0.75, speed: speed.to_f } }
    post("#{BASE_URL}/v1/text-to-speech/#{voice}?output_format=#{OUTPUT_FORMAT}", body, key_header)
  end

  def voices
    list = []
    token = nil
    MAX_PAGES.times do
      data = get_json("#{BASE_URL}/v2/voices", { page_size: PAGE_SIZE, next_page_token: token }.compact, key_header)
      list.concat(Array(data['voices']).filter_map { |item| voice(item) })
      token = data['next_page_token'].presence
      break unless data['has_more'] && token
    end
    list
  end

  # Lists one voice, which costs nothing.
  def test_connection
    get_json("#{BASE_URL}/v2/voices", { page_size: 1 }, key_header)
    nil
  rescue Error => e
    e.code
  end

  private

  def voice(item)
    id = item['voice_id'].to_s
    return unless Crm::Ai::Voice::VOICE_ID_FORMAT.match?(id)

    labels = item['labels'].is_a?(Hash) ? item['labels'].values_at('gender', 'accent', 'age').compact.join(', ') : ''
    Voice.new(id: id, name: item['name'].to_s.squish.first(80).presence || id, description: labels.squish.first(80).presence)
  end

  def key_header
    { 'xi-api-key' => @api_key }
  end

  # ElevenLabs answers a key without credits with 401 quota_exceeded.
  def error_code(status, body)
    return 'no_credits' if body.include?('quota_exceeded')

    super
  end
end
