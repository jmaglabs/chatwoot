# Recording and transcript of a WhatsApp call, made by Meta and kept in our storage (Meta deletes them after 7 days).
# `details['recording']` and `details['transcript']` hold { media_id, sha256, status }, with status
# pending (Meta says it is ready, download in progress), ready or failed.
#
# `details['captures_requested']` lists what Chatwoot asked Meta for in this call, whatever the inbox says later. Meta
# only starts recording after the announcement, so it may send nothing for a very short call: that is a missing file.
#
# `details['captures_purged_at']`: the files were deleted to protect the customer's data; a download still running or a
# late event from Meta does not bring them back.
module WhatsappVoiceCallCaptures
  extend ActiveSupport::Concern

  CAPTURES = %w[recording transcript].freeze
  # How long after the call Meta has to send the files before they are shown as missing.
  DELIVERY_WINDOW = 10.minutes

  included do
    has_one_attached :recording
    has_one_attached :transcript
    after_update_commit :check_missing_captures_later, if: :saved_change_to_ended_at?
  end

  def capture(kind)
    details[kind] || {}
  end

  def capture_ready?(kind)
    capture(kind)['status'] == 'ready' && public_send(kind).attached?
  end

  # { 'recording' => 'ready' }: what the conversation shows.
  def capture_states
    CAPTURES.index_with { |kind| capture(kind)['status'] }.compact
  end

  # What was asked for in this call, or nil for a call made before this was kept.
  def captures_requested
    details['captures_requested']
  end

  # { 'recording' => 'missing' }: asked for in a call that was answered, and Meta sent nothing in time.
  def missing_captures
    return {} if answered_at.blank? || ended_at.blank? || ended_at > DELIVERY_WINDOW.ago

    (CAPTURES & captures_requested.to_a).select { |kind| capture(kind).empty? }.index_with('missing')
  end

  # Meta may send the same event again: only a new or a failed file is downloaded. Returns whether to download it.
  def expect_capture!(kind, media)
    with_lock do
      next false if !captures_wanted? || media[:id].blank? || %w[pending ready].include?(capture(kind)['status'])

      write_capture!(kind, 'media_id' => media[:id].to_s, 'sha256' => media[:sha256].to_s, 'status' => 'pending')
    end
  end

  # False when the conversation or the files were deleted during the download: then the file is not kept.
  def store_capture!(kind, blob)
    with_lock do
      next false if !captures_wanted? || capture(kind)['status'] == 'ready'

      public_send(kind).attach(blob)
      write_capture!(kind, capture(kind).merge('status' => 'ready'))
    end
  end

  def fail_capture!(kind)
    with_lock do
      next false unless capture(kind)['status'] == 'pending'

      write_capture!(kind, capture(kind).merge('status' => 'failed'))
    end
  end

  # The call stays for the reports, without what was said in it.
  def purge_captures!
    with_lock { update!(details: details.except(*CAPTURES, Crm::Ai::CallText::KEY).merge('captures_purged_at' => Time.current.to_i)) }
    CAPTURES.each { |kind| public_send(kind).purge_later if public_send(kind).attached? }
  end

  private

  def captures_wanted?
    conversation_id.present? && details['captures_purged_at'].blank?
  end

  def check_missing_captures_later
    return if answered_at.blank? || ended_at.blank? || captures_requested.blank?

    Whatsapp::VoiceCalls::MissingCapturesJob.set(wait_until: ended_at + DELIVERY_WINDOW + 5.seconds).perform_later(id)
  end

  def write_capture!(kind, value)
    update!(details: details.merge(kind => value))
  end
end
