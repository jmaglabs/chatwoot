# Inworld voices (TTS-2) with the key of Configurações da IA > Vozes.
# https://docs.inworld.ai/api-reference/ttsAPI/texttospeech/synthesize-speech
# https://docs.inworld.ai/api-reference/voiceAPI/voiceservice/list-voices
#
# The key of the Inworld portal goes as it is copied (it is already Base64) in
# Authorization: Basic. The audio comes in Base64 inside a JSON; OGG_OPUS is a
# WhatsApp voice message. Up to 2.000 characters per call.
class Crm::Ai::Voice::Inworld < Crm::Ai::Voice::Provider
  BASE_URL = 'https://api.inworld.ai'.freeze
  MODEL = 'inworld-tts-2'.freeze
  LANGUAGE = 'pt-BR'.freeze
  PAGE_SIZE = 200
  MAX_PAGES = 3

  # The voices change with the account (its own ones too): the agent chooses one of the list.
  def self.default_voice
    nil
  end

  def self.model
    MODEL
  end

  def speak(text, voice:, speed:)
    raise Error, 'bad_answer' unless Crm::Ai::Voice::VOICE_ID_FORMAT.match?(voice.to_s)

    body = { text: text, voiceId: voice, modelId: MODEL, language: LANGUAGE,
             audioConfig: { audioEncoding: 'OGG_OPUS', speakingRate: speed.to_f } }
    audio_of(post("#{BASE_URL}/tts/v1/voice", body, key_header, max_bytes: MAX_AUDIO_BYTES * 2))
  end

  # The Brazilian Portuguese voices of the account, page by page.
  def voices
    list = []
    token = nil
    MAX_PAGES.times do
      data = get_json("#{BASE_URL}/voices/v1/voices", { filter: %(lang_code = "#{LANGUAGE}"), pageSize: PAGE_SIZE, pageToken: token }.compact,
                      key_header)
      list.concat(Array(data['voices']).filter_map { |item| voice(item) })
      token = data['nextPageToken'].presence
      break unless token
    end
    list
  end

  # Lists one voice, which costs nothing.
  def test_connection
    get_json("#{BASE_URL}/voices/v1/voices", { pageSize: 1 }, key_header)
    nil
  rescue Error => e
    e.code
  end

  private

  def audio_of(body)
    data = JSON.parse(body)
    audio = data.is_a?(Hash) ? data['audioContent'].to_s : ''
    raise Error, 'bad_answer' if audio.empty?

    Base64.strict_decode64(audio).b
  rescue JSON::ParserError, ArgumentError
    raise Error, 'bad_answer'
  end

  def voice(item)
    id = item['voiceId'].to_s
    return unless Crm::Ai::Voice::VOICE_ID_FORMAT.match?(id)

    name = item['displayName'].to_s.squish.first(80).presence || id
    Voice.new(id: id, name: name, description: gender_text(item['gender']))
  end

  def key_header
    { 'Authorization' => "Basic #{@api_key}" }
  end
end
