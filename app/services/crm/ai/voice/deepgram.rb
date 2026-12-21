# Deepgram voices (Flux TTS) with the key of Configurações da IA > Vozes.
# https://developers.deepgram.com/reference/speak/v-2/audio/generate
# https://developers.deepgram.com/docs/flux-tts/voices
#
# The voice is the model of the call (flux-<voice>-pt). The list of voices is
# the Brazilian Portuguese table of the docs: the API has no list of them.
# Opus in Ogg is a WhatsApp voice message; up to 2.000 characters per call.
class Crm::Ai::Voice::Deepgram < Crm::Ai::Voice::Provider
  BASE_URL = 'https://api.deepgram.com'.freeze
  MODEL = 'flux-tts'.freeze
  VOICES = [
    %w[flux-bianca-pt Bianca female], %w[flux-claudia-pt Claudia female], %w[flux-marcia-pt Marcia female],
    %w[flux-mariana-pt Mariana female], %w[flux-marta-pt Marta female], %w[flux-bruno-pt Bruno male],
    %w[flux-leandro-pt Leandro male], %w[flux-mateus-pt Mateus male], %w[flux-miguel-pt Miguel male],
    %w[flux-renato-pt Renato male], %w[flux-roberto-pt Roberto male], %w[flux-rodrigo-pt Rodrigo male]
  ].freeze
  VOICE_IDS = VOICES.map(&:first).freeze

  def self.default_voice
    'flux-bianca-pt'
  end

  def self.model
    MODEL
  end

  def speak(text, voice:, speed:)
    raise Error, 'bad_answer' unless VOICE_IDS.include?(voice.to_s)

    query = URI.encode_www_form(model: voice, encoding: 'opus', container: 'ogg', speed: speed.to_f)
    post("#{BASE_URL}/v2/speak?#{query}", { text: text }, key_header)
  end

  def voices
    VOICES.map { |id, name, gender| Voice.new(id: id, name: name, description: gender_text(gender)) }
  end

  # Reads the projects of the key, which costs nothing.
  def test_connection
    get_json("#{BASE_URL}/v1/projects", nil, key_header)
    nil
  rescue Error => e
    e.code
  end

  private

  def key_header
    { 'Authorization' => "Token #{@api_key}" }
  end
end
