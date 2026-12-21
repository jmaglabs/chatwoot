# One row of the "Ligações" page, the same shape for WhatsApp, phone and video calls.
#
# recording / transcript tell what the page can offer, or why there is nothing:
#   ready        the file can be played or read (recording_parts: one per agent of a transferred call)
#   pending      being prepared
#   failed       it was made, but could not be kept
#   off          not asked for in this call (turned off in the inbox)
#   none         asked for, but this call has none
#   unsupported  this kind of call has no such thing
#   nil          there was no conversation to record
class CallLogPresenter
  # How long after the call a missing file is still "being prepared" instead of "none".
  PREPARING_WINDOW = WhatsappVoiceCallCaptures::DELIVERY_WINDOW
  MODELS = { 'whatsapp' => WhatsappVoiceCall, 'twilio' => TwilioVoiceCall, 'video' => ConversationVideoCall }.freeze
  PEOPLE = { contact: { avatar_attachment: :blob } }.freeze
  INCLUDES = {
    'whatsapp' => [:agent, :conversation, { inbox: :channel, recording_attachment: :blob, transcript_attachment: :blob }.merge(PEOPLE)],
    'twilio' => [:agent, :conversation, { inbox: :channel }.merge(PEOPLE)],
    'video' => [:created_by, { conversation: { inbox: :channel }.merge(PEOPLE) }]
  }.freeze

  # keys: [source, id] in the order of the page.
  def self.rows(keys)
    calls = keys.group_by(&:first).to_h do |source, pairs|
      [source, MODELS.fetch(source).where(id: pairs.map(&:last)).includes(INCLUDES.fetch(source)).index_by(&:id)]
    end
    keys.filter_map { |source, id| calls[source][id] && new(source, calls[source][id]).payload }
  end

  def self.inbox_payload(inbox)
    { id: inbox.id, name: inbox.name, channel_type: inbox.channel_type,
      provider: inbox.channel.try(:provider), medium: inbox.channel.try(:medium) }
  end

  def self.agent_payload(agent)
    { id: agent.id, name: agent.available_name }
  end

  def initialize(source, call)
    @source = source
    @call = call
  end

  def payload
    {
      id: "#{@source}-#{@call.id}", call_id: @call.id, display_id: @call.display_id, source: @source,
      direction: video? ? 'outbound' : @call.direction, situation: situation,
      contact: contact_payload, number: number, conversation_id: @call.conversation&.display_id,
      inbox: inbox && self.class.inbox_payload(inbox), agent: agent && self.class.agent_payload(agent),
      created_at: @call.created_at.to_i, duration_seconds: duration,
      **captures, menu_choice: menu_choice
    }
  end

  # What the conversation of a phone call keeps of it, for the panel of "Ligações": the log line
  # ("Ligação recebida · 2:15 · atendida por Ana"), what the AI did (summary, or the message it took) and, with
  # transcript: true, what was said with the AI. The transcript is what was said on the phone: plain text only.
  def twilio_details(transcript: false)
    ai = @call.details['ai'].to_h
    {
      log: TwilioVoice::Notifier.new(@call).log_text,
      ai: ai['started_at'].present? || ai['outcome'].present? ? ai_payload(ai) : nil,
      ai_transcript: (ai_transcript if transcript)
    }
  end

  private

  def captures
    { recording: recording, recording_parts: recording == 'ready' ? parts : 0, transcript: transcript }
  end

  # "2 · Suporte": the keys the caller pressed in the menu of a phone call.
  def menu_choice
    @call.menu_choice_text if @source == 'twilio'
  end

  def ai_payload(result)
    { agent_name: result['agent_name'].presence, outcome: result['outcome'], summary: result['summary'].presence,
      message_taken: result['message_taken'] == true }
  end

  # The note of TwilioVoice::Ai::Finisher is "title", "Resumo: ..." (when there is one) and the lines, apart by a blank line.
  def ai_transcript
    return if @call.conversation.nil?

    note = @call.conversation.messages.find_by(source_id: "#{TwilioVoice::Ai::Finisher::NOTE_SOURCE_PREFIX}#{@call.id}")
    return if note&.content.blank?

    parts = note.content.split("\n\n").drop(1)
    summary = I18n.with_locale(TwilioVoice::Notifier.new(@call).locale) { I18n.t('twilio_voice_calls.ai.summary') }
    parts = parts.drop(1) if parts.first.to_s.start_with?("#{summary}:")
    parts.join("\n\n").presence
  end

  def video?
    @source == 'video'
  end

  def whatsapp?
    @source == 'whatsapp'
  end

  def inbox
    video? ? @call.conversation.inbox : @call.inbox
  end

  def contact
    video? ? @call.conversation.contact : @call.contact
  end

  def agent
    video? ? @call.created_by : @call.agent
  end

  # Same words as CallLogFinder, for one call.
  def situation
    return video_situation if video?
    return 'live' if @call.live?
    return 'answered' if @call.answered_at.present? || @call.completed?
    return 'no_answer' if @call.missed? && @call.outbound?

    @call.status
  end

  def video_situation
    return 'live' if @call.usable?

    @call.guest_joined_at.present? ? 'answered' : 'no_answer'
  end

  # A call in progress has no final duration yet.
  def duration
    return if situation != 'answered'
    return @call.duration_seconds unless video?

    @call.duration_seconds if @call.ended_at.present?
  end

  def number
    return contact&.phone_number if video?
    return whatsapp_number || contact&.phone_number if whatsapp?

    @call.outbound? ? @call.to_number : @call.from_number
  end

  def whatsapp_number
    # Meta may send a user id instead of the number: that is not something to show.
    digits = @call.details[@call.outbound? ? 'to' : 'from'].to_s[/\A\+?(\d+)\z/, 1]
    "+#{digits}" if digits
  end

  def contact_payload
    return if contact.blank?

    { id: contact.id, name: contact.name, phone_number: contact.phone_number, thumbnail: contact.avatar_url }
  end

  def recording
    return if situation != 'answered'
    return 'unsupported' if video?
    return capture('recording', enabled: inbox.channel.record_voice_calls?) if whatsapp?
    return 'ready' if @call.recording_sid.present?

    missing(enabled: inbox.channel.recording_enabled?)
  end

  def transcript
    return if situation != 'answered'
    return 'unsupported' unless whatsapp?

    capture('transcript', enabled: inbox.channel.transcribe_voice_calls?)
  end

  def capture(kind, enabled:)
    status = @call.capture(kind)['status']
    return missing(enabled: asked_for?(kind, enabled)) if status.blank?
    return status if status != 'ready' || (@call.capture_ready?(kind) && @call.conversation)

    'failed'
  end

  # What was asked for in the call itself. Calls made before this was kept follow the switch of the inbox.
  def asked_for?(kind, enabled)
    asked = @call.captures_requested
    asked.nil? ? enabled : asked.include?(kind)
  end

  def missing(enabled:)
    return 'off' unless enabled

    @call.ended_at.to_i > PREPARING_WINDOW.ago.to_i ? 'pending' : 'none'
  end

  def parts
    whatsapp? ? 1 : @call.recording_sids.size
  end
end
