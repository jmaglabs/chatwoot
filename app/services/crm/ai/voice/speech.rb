# A text read aloud (Crm::Ai::Voice::Speaker): the audio bytes and their type.
class Crm::Ai::Voice::Speech < Crm::Ai::Result
  attr_reader :audio, :content_type

  def initialize(audio: nil, content_type: nil, **)
    super(**)
    @audio = audio
    @content_type = content_type
  end

  # WhatsApp shows an Ogg audio as a voice message; an MP3 goes as an audio file.
  def voice_note?
    content_type == 'audio/ogg'
  end

  def filename
    voice_note? ? 'resposta.ogg' : 'resposta.mp3'
  end
end
