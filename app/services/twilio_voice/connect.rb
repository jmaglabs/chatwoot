# The agent's browser reached the TwiML App (device.connect({ params: { CallId } })).
#
#   twiml = TwilioVoice::Connect.new(call: call, params: twilio_params).perform
#
# Only the browser identity in `From` (client:cw_<account>_<user>, signed into the access token)
# is trusted; it must be the agent the call belongs to:
#   outbound `dialing`   -> dial the customer's number with the inbox number as caller ID
#   inbound  `accepting` -> join the conference where the customer waits
#   transfer `accepting` -> same, for the agent who accepted the transfer
# Anything else (another agent, a finished call, a replayed request) hangs up.
class TwilioVoice::Connect
  def initialize(call:, params:)
    @call = call
    @params = params
  end

  def perform
    return TwilioVoice::Twiml.hangup unless own_call?

    @call.customer_in_conference? ? join_conference : dial_customer
  end

  private

  def own_call?
    user_id = Channel::TwilioVoice.user_id_from_identity(@params['From'], @call.account_id)
    user_id.present? && user_id == @call.expected_agent_id
  end

  def dial_customer
    claimed = @call.with_lock do
      next false unless @call.dialing? && @call.provider_call_id.start_with?('pending-')

      @call.update!(provider_call_id: @params['CallSid'].to_s, twilio_status: @params['CallStatus'])
    end
    claimed ? TwilioVoice::Twiml.dial_number(@call) : TwilioVoice::Twiml.hangup
  end

  def accepted?
    @call.accepting? || @call.transfer&.dig('state') == 'accepting'
  end

  def join_conference
    joined = @call.with_lock do
      next false unless accepted? && @call.details['agent_call_sid'].blank?

      @call.update!(details: @call.details.merge('agent_call_sid' => @params['CallSid'].to_s))
    end
    joined ? TwilioVoice::Twiml.agent_joins(@call) : TwilioVoice::Twiml.hangup
  end
end
