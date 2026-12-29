# What was said in a phone call, for the audit (Crm::Ai::DailyAudit), from what the call has:
#   - lines: the text that is ready and costs nothing: the transcript WhatsApp made, the note of a call
#     the AI answered (TwilioVoice::Ai::NoteTranscript) or the recording this class already transcribed;
#   - recorded?: without a text, there is a recording to transcribe;
#   - transcribe: turns the recording into text (paid, Crm::Ai::Transcriber) and keeps it in the call,
#     part by part (a transferred phone call has one recording per agent), so no part is paid twice.
#
#   text = Crm::Ai::CallText.new(call)
#   text.transcribe if text.lines.empty? && text.recorded?  # => nil, or the Crm::Ai::Result that failed
#
# The text kept (details[KEY]) goes away with the recording, when the customer's data is deleted.
class Crm::Ai::CallText
  KEY = 'ai_transcription'.freeze
  SPEAKERS = { 'agent' => 'Human agent', 'contact' => 'Customer' }.freeze
  AI_SPEAKERS = { 'caller' => 'Customer', 'ai' => 'AI agent' }.freeze
  NO_SPEAKERS = '[Automatic transcription of the recording: it does not say who is speaking. Tell the customer and the attendant ' \
                'apart by what they say.]'.freeze
  CUT = '[The call goes on, but the rest was left out.]'.freeze
  LINE_CHARS = 600
  # About 25 minutes of talk: the whole call, in almost every case.
  MAX_CHARS = 24_000
  # A call is longer than a voice message; above this, the size of the file (Crm::Ai::AudioFile) stops it anyway.
  MAX_SECONDS = 25.minutes.to_i

  # Why a recording gave no text, when trying again would end the same way.
  NO_SPEECH = 'no_speech'.freeze
  FINAL = [NO_SPEECH, 'audio_too_long', 'audio_too_big', 'audio_format'].freeze

  attr_reader :call

  def initialize(call)
    @call = call
  end

  def lines
    @lines ||= fit(ready_lines)
  end

  def recorded?
    files.any?
  end

  # nil when all of it is in text now (#lines is empty when nobody speaks), or the result of the part that failed.
  # Raises Crm::Ai::MediaError when a recording cannot be read or no AI of the account hears audio.
  def transcribe
    files.each do |key, blob|
      next if parts.key?(key)

      result = transcriber.call(audio(blob))
      return result unless result.ok?

      keep(key, result.content)
    end
    @lines = nil
  end

  private

  def whatsapp?
    call.is_a?(WhatsappVoiceCall)
  end

  def ready_lines
    whatsapp_lines.presence || ai_lines.presence || transcribed_lines
  end

  # A file that cannot be read is as if there was none.
  def whatsapp_lines
    return [] unless whatsapp? && call.capture_ready?('transcript')

    Whatsapp::VoiceCalls::Transcript.new(call).to_text(SPEAKERS).split("\n")
  rescue StandardError => e
    Rails.logger.warn("[Crm::Ai::CallText] transcript of WhatsappVoiceCall #{call.id}: #{e.class}")
    []
  end

  # Only of a call the AI took to the end: in the others the note is not what the person who took it said.
  def ai_lines
    return [] if whatsapp? || !call.answered_by_ai?

    TwilioVoice::Ai::NoteTranscript.new(call).lines(AI_SPEAKERS)
  end

  # Only with every part, so no agent of a transferred call is rated by half of it.
  def transcribed_lines
    return [] if files.empty? || files.keys.any? { |key| !parts.key?(key) }

    text = files.keys.filter_map { |key| parts[key].presence }
    text.empty? ? [] : [NO_SPEAKERS, *text.flat_map { |part| sentences(part) }]
  end

  # Lines of whole sentences, each up to LINE_CHARS.
  def sentences(text)
    text.squish.split(/(?<=[.!?…])\s+/).flat_map { |sentence| sentence.scan(/.{1,#{LINE_CHARS}}(?:\s+|\z)|.{1,#{LINE_CHARS}}/o) }
        .each_with_object([]) do |sentence, list|
      sentence = sentence.strip
      fits = list.any? && list.last.length + sentence.length < LINE_CHARS
      fits ? list[-1] = "#{list.last} #{sentence}" : list << sentence
    end
  end

  def fit(list)
    size = 0
    kept = list.map { |line| line.squish.truncate(LINE_CHARS) }.take_while { |line| (size += line.length + 1) <= MAX_CHARS }
    kept.size < list.size ? [*kept, CUT] : kept
  end

  # { key of the part => its file }, in order. A phone call nobody took has nothing of an attendant in it.
  def files
    @files ||= whatsapp? ? whatsapp_files : phone_files
  end

  def whatsapp_files
    call.capture_ready?('recording') ? { 'recording' => call.recording.blob } : {}
  end

  def phone_files
    return {} if call.agent_id.nil? && !call.answered_by_ai?

    call.recording_sids.index_with { |sid| call.stored_recording(sid)&.blob }.compact
  end

  def parts
    call.details.dig(KEY, 'parts').to_h
  end

  # Nothing is kept of a call whose recording was deleted meanwhile (the customer's data, or the conversation).
  def keep(key, text)
    call.with_lock do
      next if call.details.values_at('captures_purged_at', 'recordings_purged_at').any?

      call.update!(details: call.details.merge(KEY => { 'parts' => parts.merge(key => text) }))
    end
  rescue ActiveRecord::RecordNotFound
    nil
  end

  def audio(blob)
    Crm::Ai::AudioFile.check_size!(blob.byte_size)
    Crm::Ai::AudioFile.new(download(blob), max_seconds: MAX_SECONDS)
  end

  def download(blob)
    blob.download
  rescue StandardError => e
    Rails.logger.warn("[Crm::Ai::CallText] recording of #{call.class.name} #{call.id}: #{e.class}")
    raise Crm::Ai::MediaError, 'audio_unreadable'
  end

  # The recording is of a person, so it goes to the main AI of the account and its reserves.
  def transcriber
    Crm::Ai::Transcriber.new(account: call.account, source: call, conversation: call.conversation,
                             provider: Crm::Ai::AccountProvider.without_agent(call.account))
  end
end
