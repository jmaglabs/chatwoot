# Transcript document of a call made by Meta, reduced to what people read: who spoke, when and what.
# The text is whatever was said on the phone, so it is untrusted: callers show it as plain text only.
class Whatsapp::VoiceCalls::Transcript
  SPEAKERS = { 'business' => 'agent', 'customer' => 'contact' }.freeze
  CHANNELS = { 0 => 'agent', 1 => 'contact' }.freeze

  def initialize(call)
    @call = call
  end

  def payload
    { language: transcript['language'].presence, segments: segments }
  end

  # No segments and no text: nobody spoke, or Meta does not support the language.
  def segments
    @segments ||= spoken_segments.presence || whole_text
  end

  # Text file of the data export: "0:05 Atendente: Bom dia".
  def to_text(names)
    segments.map { |segment| [clock(segment[:start]), names[segment[:speaker]]].compact.join(' ') + ": #{segment[:text]}" }.join("\n")
  end

  private

  def transcript
    @transcript ||= begin
      data = JSON.parse(@call.transcript.download)
      data.is_a?(Hash) && data['transcript'].is_a?(Hash) ? data['transcript'] : {}
    rescue JSON::ParserError
      {}
    end
  end

  def spoken_segments
    Array(transcript['segments']).grep(Hash).filter_map do |segment|
      text = segment['text'].to_s.squish
      next if text.blank?

      { start: segment['start'].to_f, speaker: SPEAKERS[segment['speaker'].to_s.downcase] || CHANNELS[segment['channel']], text: text }
    end
  end

  def whole_text
    text = transcript['text'].to_s.squish
    text.present? ? [{ start: 0.0, speaker: nil, text: text }] : []
  end

  def clock(seconds)
    format('%<minutes>d:%<seconds>02d', minutes: seconds.to_i / 60, seconds: seconds.to_i % 60)
  end
end
