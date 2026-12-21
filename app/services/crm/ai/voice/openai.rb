# OpenAI voices (POST /v1/audio/speech) with the OpenAI key of Provedores.
# https://platform.openai.com/docs/api-reference/audio/createSpeech
#
# OpenAI turns these speech models off on 06/01/2027; after that the calls fail
# and the agent answers in text (the reason goes to Execuções).
class Crm::Ai::Voice::Openai < Crm::Ai::Voice::Provider
  BASE_URL = 'https://api.openai.com/v1'.freeze
  MODEL = 'gpt-4o-mini-tts'.freeze
  VOICES = %w[alloy ash ballad coral echo fable nova onyx sage shimmer verse marin cedar].freeze

  def self.default_voice
    'coral'
  end

  def self.model
    MODEL
  end

  def speak(text, voice:, speed:)
    body = { model: MODEL, input: text, voice: VOICES.include?(voice) ? voice : self.class.default_voice, response_format: 'opus',
             speed: speed.to_f }
    post("#{BASE_URL}/audio/speech", body, bearer)
  end

  def voices
    VOICES.map { |id| Voice.new(id: id, name: id.capitalize, description: nil) }
  end

  # Reads the model, which costs nothing.
  def test_connection
    get_json("#{BASE_URL}/models/#{MODEL}", nil, bearer)
    nil
  rescue Error => e
    e.code
  end

  private

  def bearer
    { 'Authorization' => "Bearer #{@api_key}" }
  end

  # OpenAI answers a key without credits with 429 insufficient_quota.
  def error_code(status, body)
    return 'no_credits' if status == 429 && body.include?('insufficient_quota')

    super
  end
end
