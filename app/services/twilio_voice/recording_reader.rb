# MP3 of one part of a Twilio call for who listens or downloads: our copy or, while it does not exist
# (or the storage does not answer), the original at Twilio.
class TwilioVoice::RecordingReader
  def initialize(call, part: 0)
    @call = call
    @part = part
  end

  # Raises TwilioVoice::RecordingFetcher::Error when there is no copy and Twilio does not have it either.
  def read
    stored || TwilioVoice::RecordingFetcher.new(@call, part: @part).fetch
  end

  private

  def stored
    return if @part.negative?

    @call.stored_recording(@call.recording_sids[@part])&.download
  rescue StandardError => e
    Rails.logger.warn("[TWILIO_VOICE] stored recording unavailable call_id=#{@call.id}: #{e.class}")
    nil
  end
end
