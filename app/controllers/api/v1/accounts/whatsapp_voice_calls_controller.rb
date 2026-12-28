# Agent actions on WhatsApp calls. The browser does WebRTC with Meta directly; this controller
# only relays SDP and actions to the Calling API with the inbox token.
#
# Received calls:
#   pre_accept: first agent to answer claims the call, Meta gets the SDP answer (pre_accept)
#   accept:     after the WebRTC connection is up, the same answer is sent with `accept`
#   reject / terminate
# Calls made by the agent (business-initiated):
#   outbound_status:    permission and blockers for the "Ligar" panel of a conversation
#   request_permission: sends the "Podemos ligar?" button message, or an approved template with that button
#   create:             sends the browser's SDP offer (action connect); Meta's answer comes by webhook
#                       and the agent's browser reads it with #show
# After the call, for who can see the conversation (also with the calls resource off: the data is already here):
#   recording / transcript: stored file of the call; Meta's link and the inbox token never reach the browser
#                           (recording with download=1: administrators)
class Api::V1::Accounts::WhatsappVoiceCallsController < Api::V1::Accounts::BaseController
  include ReplyRuleGuard
  include CallRecordingDownload

  requires_account_module :whatsapp_calls, except: [:recording, :transcript]
  requires_account_module :whatsapp_outbound_calls, only: [:create, :outbound_status, :request_permission]
  before_action :ensure_agent
  before_action -> { require_permission!('call_make') }, only: [:create, :outbound_status, :request_permission]
  before_action -> { require_permission!('call_recording') }, only: [:recording, :transcript]
  before_action :ensure_can_download_recording, only: [:recording]
  before_action :fetch_call, except: [:index, :create, :outbound_status, :request_permission, :recording, :transcript]
  before_action :fetch_captured_call, only: [:recording, :transcript]
  before_action :fetch_conversation, only: [:create, :outbound_status, :request_permission]
  before_action :ensure_inbox_member, only: [:create, :outbound_status, :request_permission]
  before_action :ensure_taken!, only: [:request_permission]

  # Calls still ringing in the inboxes the user can answer: own inboxes, or all for administrators (restores the ringer after a reload).
  def index
    calls = WhatsappVoiceCall.inbound.ringing
                             .where(account_id: Current.account.id, inbox_id: Current.user.assigned_inboxes.select(:id))
                             .where('created_at > ?', WhatsappVoiceCall::RING_WINDOW.ago)
                             .includes(:inbox, :contact, :conversation, :agent)
    calls = role_scope.apply_to_calls(calls)
    render json: { payload: calls.map(&:push_payload) }
  end

  def show
    return render json: @call.push_payload.merge(sdp_offer: @call.ringing? ? @call.sdp_offer : nil) if @call.inbound?

    own_call = @call.agent_id == Current.user.id && @call.live?
    render json: @call.push_payload.merge(sdp_answer: own_call ? @call.sdp_answer : nil)
  end

  def outbound_status
    render json: outbound.status
  end

  def request_permission
    message = outbound.request_permission!(params[:body], template: permission_template_param, variables: permission_variables_param)
    render json: { message_id: message.id, status: Whatsapp::VoiceCalls::Outbound.new(conversation: @conversation, user: Current.user).status }
  rescue Whatsapp::VoiceCalls::Outbound::Blocked => e
    render_blocked(e)
  end

  def create
    @call = outbound.dial!(params.require(:sdp_offer).to_s)
    render json: @call.push_payload
  rescue Whatsapp::VoiceCalls::Outbound::Blocked => e
    render_blocked(e)
  rescue Whatsapp::VoiceCalls::ApiClient::Error => e
    render_meta_error(e)
  end

  def pre_accept
    sdp_answer = params.require(:sdp_answer).to_s
    return render_conflict unless claim_call(sdp_answer)

    api_client.pre_accept(@call.provider_call_id, sdp_answer)
    notify_and_render
  rescue Whatsapp::VoiceCalls::ApiClient::Error => e
    release_claim
    render_meta_error(e)
  end

  def accept
    return render_conflict unless @call.accepting? && @call.agent_id == Current.user.id

    api_client.accept(@call.provider_call_id, @call.sdp_answer, callback_data: "chatwoot-call-#{@call.id}")
    @call.update!(status: 'in_progress', answered_at: Time.zone.now, sdp_offer: nil,
                  details: @call.details.merge('captures_requested' => @call.inbox.channel.voice_call_captures))
    notify_and_render
  rescue Whatsapp::VoiceCalls::ApiClient::Error => e
    close_call('failed', error: e)
    render_meta_error(e)
  end

  def reject
    return render_conflict unless @call.ringing?

    api_client.reject(@call.provider_call_id)
    close_call('rejected')
    render json: @call.push_payload
  rescue Whatsapp::VoiceCalls::ApiClient::Error => e
    render_meta_error(e)
  end

  def terminate
    return render json: @call.push_payload if @call.ended?
    return render_conflict unless can_terminate?

    begin
      api_client.terminate(@call.provider_call_id) unless @call.provider_call_id.start_with?('pending-')
    rescue Whatsapp::VoiceCalls::ApiClient::Error => e
      Rails.logger.warn("[WHATSAPP_VOICE_CALL] terminate failed call_id=#{@call.id}: #{e.message}")
    end
    close_call(@call.answered_at.present? ? 'completed' : 'missed')
    render json: @call.push_payload
  end

  def recording
    send_recording(@call.recording.download, type: 'audio/ogg', extension: 'ogg')
  end

  def transcript
    response.headers['Cache-Control'] = 'private, no-store'
    render json: Whatsapp::VoiceCalls::Transcript.new(@call).payload
  end

  private

  def ensure_agent
    raise Pundit::NotAuthorizedError unless Current.user.is_a?(User)
  end

  def fetch_call
    @call = role_scope.apply_to_calls(WhatsappVoiceCall.where(account_id: Current.account.id)).find(params[:id])
    raise Pundit::NotAuthorizedError unless Current.user.assigned_inboxes.exists?(id: @call.inbox_id)
  end

  def role_scope
    @role_scope ||= Conversations::RoleScope.new(Current.account_user)
  end

  def fetch_captured_call
    @call = WhatsappVoiceCall.where(account_id: Current.account.id).where.not(conversation_id: nil).find(params[:id])
    authorize @call.conversation, :show?
    head :not_found unless @call.capture_ready?(action_name)
  end

  def fetch_conversation
    @conversation = Current.account.conversations.find_by!(display_id: params.require(:conversation_id))
  end

  # Agents outside the conversation's inbox get a bare 403: no contact, request or call data.
  def ensure_inbox_member
    render json: { error: 'not_inbox_member' }, status: :forbidden unless outbound.inbox_member?
  end

  def outbound
    @outbound ||= Whatsapp::VoiceCalls::Outbound.new(conversation: @conversation, user: Current.user)
  end

  def permission_template_param
    template = params[:template]
    return if template.blank?

    template.permit(:name, :language).to_h.symbolize_keys
  end

  def permission_variables_param
    variables = params[:variables]
    return {} if variables.blank?

    variables.permit!.to_h.transform_values(&:to_s)
  end

  def render_blocked(error)
    status = error.reason == 'not_inbox_member' ? :forbidden : :unprocessable_entity
    render json: { error: error.reason }, status: status
  end

  def api_client
    @api_client ||= Whatsapp::VoiceCalls::ApiClient.new(@call.inbox.channel)
  end

  # Atomic: only one agent can move a ringing call to `accepting`.
  def claim_call(sdp_answer)
    @call.with_lock do
      next false unless @call.ringing?

      @call.update!(status: 'accepting', agent: Current.user, sdp_answer: sdp_answer)
      role_scope.join!(@call.conversation)
      true
    end
  end

  def release_claim
    @call.with_lock do
      @call.update!(status: 'ringing', agent: nil, sdp_answer: nil) if @call.accepting? && @call.agent_id == Current.user.id
    end
    Whatsapp::VoiceCalls::Notifier.new(@call).updated!
  end

  def close_call(status, error: nil)
    @call.with_lock do
      attrs = { status: status, ended_at: Time.zone.now, sdp_offer: nil }
      attrs[:agent] = Current.user if status == 'rejected'
      attrs[:sdp_answer] = nil if @call.outbound?
      attrs[:duration_seconds] = (Time.zone.now - @call.answered_at).round if @call.answered_at.present?
      @call.assign_attributes(error_code: error.code, error_message: error.message.truncate(250)) if error
      @call.update!(attrs)
    end
    Whatsapp::VoiceCalls::Notifier.new(@call).updated!
  end

  def can_terminate?
    @call.agent_id == Current.user.id || Current.account_user&.administrator?
  end

  def notify_and_render
    Whatsapp::VoiceCalls::Notifier.new(@call).updated!
    render json: @call.push_payload
  end

  def render_conflict
    render json: { error: 'call_unavailable', payload: @call.reload.push_payload }, status: :conflict
  end

  def render_meta_error(error)
    message = Whatsapp::VoiceCalls::MetaErrorText.text(error.code, error.message, Current.account)
    render json: { error: message, code: error.code }, status: :unprocessable_entity
  end
end
