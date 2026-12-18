# Recording and transcript of a WhatsApp call, made by Meta and kept in our storage (Meta deletes them after 7 days).
# `details['recording']` and `details['transcript']` hold { media_id, sha256, status }, with status
# pending (Meta says it is ready, download in progress), ready or failed.
module WhatsappVoiceCallCaptures
  extend ActiveSupport::Concern

  CAPTURES = %w[recording transcript].freeze

  included do
    has_one_attached :recording
    has_one_attached :transcript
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

  # Meta may send the same event again: only a new or a failed file is downloaded. Returns whether to download it.
  def expect_capture!(kind, media)
    with_lock do
      next false if conversation_id.blank? || media[:id].blank? || %w[pending ready].include?(capture(kind)['status'])

      write_capture!(kind, 'media_id' => media[:id].to_s, 'sha256' => media[:sha256].to_s, 'status' => 'pending')
    end
  end

  # False when the conversation was deleted during the download: then the file is not kept.
  def store_capture!(kind, blob)
    with_lock do
      next false if conversation_id.blank? || capture(kind)['status'] == 'ready'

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
    CAPTURES.each { |kind| public_send(kind).purge_later if public_send(kind).attached? }
    update!(details: details.except(*CAPTURES))
  end

  private

  def write_capture!(kind, value)
    update!(details: details.merge(kind => value))
  end
end
