# ElevenLabs voices through OpenRouter, with the OpenRouter key of Integrações.
# https://openrouter.ai/docs/guides/overview/multimodal/tts
# https://openrouter.ai/docs/api/api-reference/api-keys/get-current-api-key
#
# OpenRouter reads the text with an ElevenLabs model (POST /audio/speech, the
# shape of OpenAI's) and answers the audio bytes. ElevenLabs answers there only
# MP3 or PCM, so the reply goes to WhatsApp as an MP3 audio, not as a voice
# message. The voice of the agent is the model and the voice together
# ("eleven-v4-turbo--george"): the price changes with the model. The premade
# voices come from the public list of speech models, which costs nothing.
class Crm::Ai::Voice::Openrouter < Crm::Ai::Voice::Provider
  BASE_URL = 'https://openrouter.ai/api/v1'.freeze
  # A voice of the list: the model and its price come with it, for the screen.
  ModelVoice = Data.define(:id, :name, :description, :group, :price_per_thousand, :speed)
  # The ElevenLabs models of OpenRouter that read Portuguese, in the order of the
  # screen: key in the voice id => [OpenRouter model, name, speed setting].
  # Eleven v4 and v4 Turbo publish no speed setting: they read at their own pace.
  MODELS = {
    'eleven-v4-turbo' => ['elevenlabs/eleven-v4-turbo', 'Eleven v4 Turbo', false],
    'eleven-v4' => ['elevenlabs/eleven-v4', 'Eleven v4', false],
    'eleven-v3-conversational' => ['elevenlabs/eleven-v3-conversational', 'Eleven v3 Conversational', true],
    'eleven-v3' => ['elevenlabs/eleven-v3', 'Eleven v3', true],
    'eleven-flash-v2-5' => ['elevenlabs/eleven-flash-v2.5', 'Eleven Flash v2.5', true],
    'eleven-turbo-v2-5' => ['elevenlabs/eleven-turbo-v2.5', 'Eleven Turbo v2.5', true],
    'eleven-multilingual-v2' => ['elevenlabs/eleven-multilingual-v2', 'Eleven Multilingual v2', true]
  }.freeze
  SEPARATOR = '--'.freeze
  VOICE_NAME_FORMAT = /\A[A-Za-z0-9_]{1,60}\z/

  # The agent chooses a model and a voice of the list.
  def self.default_voice
    nil
  end

  # The cheapest model, for the price of the service on the screen.
  def self.model
    MODELS.fetch('eleven-v4-turbo').first
  end

  def self.models
    MODELS.values.map(&:first)
  end

  # The OpenRouter model of a voice of the agent, or nil when it is not one of the list.
  def self.model_for(voice)
    MODELS[voice.to_s.split(SEPARATOR, 2).first]&.first
  end

  def speak(text, voice:, speed:)
    key, name = voice.to_s.split(SEPARATOR, 2)
    model, _label, speed_setting = MODELS[key]
    raise Error, 'bad_answer' unless model && VOICE_NAME_FORMAT.match?(name.to_s)

    body = { model: model, input: text, voice: name, response_format: 'mp3' }
    body[:speed] = speed.to_f if speed_setting
    post("#{BASE_URL}/audio/speech", body, key_header)
  end

  # The premade voices of each model, from the public list of speech models.
  def voices
    data = get_json("#{BASE_URL}/audio/speech/models", nil, {})
    published = Array(data.is_a?(Hash) ? data['data'] : data).select { |item| item.is_a?(Hash) }.index_by { |item| item['id'] }
    MODELS.flat_map do |key, (model, label, speed_setting)|
      voice_names(published[model]).map do |name|
        ModelVoice.new(id: "#{key}#{SEPARATOR}#{name}", name: name.capitalize, description: label, group: label,
                       price_per_thousand: Crm::Ai::Voice.price_per_thousand_of(model), speed: speed_setting)
      end
    end
  end

  # Reads the key itself, which costs nothing.
  def test_connection
    get_json("#{BASE_URL}/key", nil, key_header)
    nil
  rescue Error => e
    e.code
  end

  private

  def voice_names(item)
    speech = Array(item&.dig('output_modalities')).find { |modality| modality.is_a?(Hash) && modality['type'] == 'speech' }
    values = speech&.dig('supported_parameters', 'voice', 'values')
    Array(values).map(&:to_s).select { |name| VOICE_NAME_FORMAT.match?(name) }.uniq
  end

  def key_header
    { 'Authorization' => "Bearer #{@api_key}" }
  end
end
