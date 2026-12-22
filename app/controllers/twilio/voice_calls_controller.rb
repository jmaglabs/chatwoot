# Twilio webhooks of the "Ligação (Twilio)" inboxes. Every request must carry a valid
# X-Twilio-Signature made with the auth token of the inbox it belongs to (403 otherwise),
# and come from that inbox's Twilio account.
#
#   POST /twilio/voice/outbound                     TwiML App Voice URL (agent's browser, CallId param)
#   POST /twilio/voice/:webhook_token/incoming      Voice URL of the number (customer calls)
#   POST /twilio/voice/:webhook_token/status        Status Callback (number and dialed customer leg)
#   POST /twilio/voice/:webhook_token/dial_complete <Dial action> of an outbound call
#   POST /twilio/voice/:webhook_token/conference    conference events of a received or transferred call
#   POST /twilio/voice/:webhook_token/recording     recording ready
#   POST /twilio/voice/:webhook_token/menu          <Gather action> of the "Menu de atendimento" (TwilioVoice::MenuFlow)
#   POST /twilio/voice/:webhook_token/forward_done  <Dial action> of a menu key that forwards to an external number
#   POST /twilio/voice/:webhook_token/voicemail_done <Record action> of a message left in the menu
#   POST /twilio/voice/:webhook_token/ai_done       <Connect action> of a call the AI answered (TwilioVoice::Ai::Done)
#   GET  /twilio/voice/:webhook_token/media_stream  its audio WebSocket: TwilioVoice::Ai::StreamEndpoint, not this controller
class Twilio::VoiceCallsController < ApplicationController
  include TwilioWebhookVerification

  CALL_EVENTS = %w[status dial_complete conference recording ai_done menu forward_done voicemail_done].freeze
  # Events whose answer is the next TwiML of the call.
  TWIML_EVENTS = %w[ai_done menu forward_done voicemail_done].freeze

  before_action :find_target
  before_action :verify_request!

  def outbound
    render_twiml(TwilioVoice::Connect.new(call: @call, params: twilio_params).perform)
  end

  def incoming
    render_twiml(TwilioVoice::Inbound.new(channel: @channel, params: twilio_params).perform)
  end

  def event # rubocop:disable Metrics/CyclomaticComplexity
    return head(:not_found) unless CALL_EVENTS.include?(params[:event])
    return render_twiml(twiml_answer) if TWIML_EVENTS.include?(params[:event])

    updater = TwilioVoice::StatusUpdate.new(@call, twilio_params)
    case params[:event]
    when 'status' then updater.call_status
    when 'dial_complete' then updater.dial_complete
    when 'conference' then updater.conference
    when 'recording' then updater.recording
    end
    # The <Dial action> answer is the rest of the browser leg: end it.
    params[:event] == 'dial_complete' ? render_twiml(TwilioVoice::Twiml.hangup) : head(:no_content)
  end

  private

  def twiml_answer
    flow = TwilioVoice::MenuFlow.new(@call)
    case params[:event]
    when 'ai_done' then TwilioVoice::Ai::Done.new(@call).perform
    when 'forward_done' then flow.forward_done(dial_status: twilio_params['DialCallStatus'], dial_duration: twilio_params['DialCallDuration'])
    when 'voicemail_done' then flow.voicemail_done(seconds: twilio_params['RecordingDuration'])
    else flow.answer(step: params[:step], menu_id: params[:menu_id], digits: request.request_parameters['Digits'])
    end
  end

  def find_target
    action_name == 'outbound' ? find_outbound_call : find_inbox_target
    head :not_found unless @channel.is_a?(Channel::TwilioVoice) && (action_name == 'incoming' || @call)
  end

  # The TwiML App URL is shared by every inbox of the installation: the call id the browser sent decides.
  def find_outbound_call
    @call = TwilioVoiceCall.find_by(id: request.request_parameters['CallId'].to_s)
    @channel = @call&.inbox&.channel
  end

  def find_inbox_target
    @channel = Channel::TwilioVoice.find_by(webhook_token: params[:webhook_token].to_s)
    @call = find_call if @channel && action_name == 'event'
  end

  # call_id is in the URLs this inbox gave Twilio; the number's own Status Callback only has the CallSid.
  def find_call
    calls = TwilioVoiceCall.where(inbox_id: @channel.inbox&.id)
    return calls.find_by(id: params[:call_id]) if params[:call_id].present?

    call_sid = request.request_parameters['CallSid'].to_s
    calls.find_by(provider_call_id: call_sid) || calls.find_by(customer_call_sid: call_sid) if call_sid.present?
  end

  def verify_request!
    return if signed_by_twilio? && request.request_parameters['AccountSid'] == @channel.account_sid

    Rails.logger.warn("[TWILIO_VOICE] rejected webhook channel_id=#{@channel.id} action=#{action_name}")
    head :forbidden
  end

  # Behind a proxy the URL Twilio signed is the public one (FRONTEND_URL); try both.
  def signed_by_twilio?
    public_url = "#{ENV.fetch('FRONTEND_URL', '').chomp('/')}#{request.fullpath}"
    [request.original_url, public_url].uniq.any? { |url| valid_twilio_signature?(@channel.auth_token, url) }
  end

  def twilio_params
    request.request_parameters.slice(
      'AccountSid', 'CallSid', 'ParentCallSid', 'From', 'To', 'CallerName', 'CallStatus', 'CallDuration',
      'DialCallSid', 'DialCallStatus', 'DialCallDuration', 'StatusCallbackEvent', 'ConferenceSid', 'FriendlyName',
      'RecordingSid', 'RecordingStatus', 'RecordingDuration', 'ErrorCode', 'ErrorMessage'
    )
  end

  def render_twiml(twiml)
    render xml: twiml
  end
end
