# What was said between the caller and the AI in a phone call, from the private note the AI left in the
# conversation (TwilioVoice::Ai::Finisher), the only place that keeps it. It is what was said on the phone:
# untrusted, shown as plain text only.
#
#   note = TwilioVoice::Ai::NoteTranscript.new(call)
#   note.text                                            # => "Cliente: Bom dia\nBia: Bom dia!", or nil
#   note.lines('caller' => 'Customer', 'ai' => 'AI agent') # => ["Customer: Bom dia", "AI agent: Bom dia!"]
class TwilioVoice::Ai::NoteTranscript
  def initialize(call)
    @call = call
  end

  # Without the title of the note and the summary.
  def text
    return if note&.content.blank?

    parts = note.content.split("\n\n").drop(1)
    parts = parts.drop(1) if parts.first.to_s.start_with?("#{translate('summary')}:")
    parts.join("\n\n").presence
  end

  # The same lines with other names for who speaks.
  def lines(names)
    prefixes = names.to_h { |speaker, name| ["#{translate("speaker.#{speaker}")}: ", "#{name}: "] }
    text.to_s.split("\n").filter_map do |line|
      prefix = prefixes.keys.find { |start| line.start_with?(start) }
      (prefix ? line.sub(prefix) { prefixes[prefix] } : line).squish.presence
    end
  end

  private

  def note
    return if @call.conversation.nil?

    @note ||= @call.conversation.messages.find_by(source_id: "#{TwilioVoice::Ai::Finisher::NOTE_SOURCE_PREFIX}#{@call.id}")
  end

  def translate(key)
    I18n.t("twilio_voice_calls.ai.#{key}", locale: TwilioVoice::Notifier.new(@call).locale)
  end
end
