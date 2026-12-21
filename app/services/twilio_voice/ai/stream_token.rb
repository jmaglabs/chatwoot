# One-use proof that a Media Stream WebSocket belongs to a call this server answered with the AI.
# It goes to Twilio inside the TwiML (<Parameter name="token">) and comes back in the `start`
# event of the stream (customParameters): Twilio does not keep query strings in the stream URL.
#
#   token = TwilioVoice::Ai::StreamToken.issue(call)
#   TwilioVoice::Ai::StreamToken.call_id(token, call_sid)  # => call id, or nil when it is not valid
module TwilioVoice::Ai::StreamToken
  PURPOSE = 'twilio_voice_ai_stream'.freeze
  TTL = 2.minutes

  module_function

  def issue(call)
    verifier.generate({ 'call_id' => call.id, 'call_sid' => call.provider_call_id }, expires_in: TTL, purpose: PURPOSE)
  end

  def call_id(token, call_sid)
    data = verifier.verified(token.to_s, purpose: PURPOSE)
    data['call_id'] if data.is_a?(Hash) && call_sid.present? && data['call_sid'] == call_sid
  rescue ActiveSupport::MessageVerifier::InvalidSignature, ArgumentError
    nil
  end

  def verifier
    Rails.application.message_verifier(PURPOSE)
  end
end
