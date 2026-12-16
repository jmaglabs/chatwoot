# Agent actions on received WhatsApp calls. The browser does WebRTC with Meta directly; this
# controller only relays the SDP answer and actions to the Calling API with the inbox token.
#
#   pre_accept: first agent to answer claims the call, Meta gets the SDP answer (pre_accept)
#   accept:     after the WebRTC connection is up, the same answer is sent with `accept`
#   reject / terminate
class Api::V1::Accounts::WhatsappVoiceCallsController < Api::V1::Accounts::BaseController
  before_action :ensure_agent
  before_action :fetch_call, except: :index

  # Calls still ringing in the inboxes the agent is a member of (restores the ringer after a reload).
  def index
    calls = WhatsappVoiceCall.ringing
                             .where(account_id: Current.account.id, inbox_id: Current.user.inboxes.select(:id))
                             .where('created_at > ?', WhatsappVoiceCall::RING_WINDOW.ago)
                             .includes(:inbox, :contact, :conversation, :agent)
    render json: { payload: calls.map(&:push_payload) }
  end

  def show
    render json: @call.push_payload.merge(sdp_offer: @call.ringing? ? @call.sdp_offer : nil)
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
    @call.update!(status: 'in_progress', answered_at: Time.zone.now, sdp_offer: nil)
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
      api_client.terminate(@call.provider_call_id)
    rescue Whatsapp::VoiceCalls::ApiClient::Error => e
      Rails.logger.warn("[WHATSAPP_VOICE_CALL] terminate failed call_id=#{@call.id}: #{e.message}")
    end
    close_call(@call.answered_at.present? ? 'completed' : 'missed')
    render json: @call.push_payload
  end

  private

  def ensure_agent
    raise Pundit::NotAuthorizedError unless Current.user.is_a?(User)
  end

  def fetch_call
    @call = WhatsappVoiceCall.where(account_id: Current.account.id).find(params[:id])
    raise Pundit::NotAuthorizedError unless Current.user.assigned_inboxes.exists?(id: @call.inbox_id)
  end

  def api_client
    @api_client ||= Whatsapp::VoiceCalls::ApiClient.new(@call.inbox.channel)
  end

  # Atomic: only one agent can move a ringing call to `accepting`.
  def claim_call(sdp_answer)
    @call.with_lock do
      next false unless @call.ringing?

      @call.update!(status: 'accepting', agent: Current.user, sdp_answer: sdp_answer)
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
    render json: { error: error.message, code: error.code }, status: :unprocessable_entity
  end
end
