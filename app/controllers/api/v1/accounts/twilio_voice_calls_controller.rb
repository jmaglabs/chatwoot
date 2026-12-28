# Agent side of the "Ligação (Twilio)" inboxes. The browser talks to Twilio with the Voice JS SDK
# and an access token from here; numbers, caller ID and permissions are decided on the server.
#
#   origins    voice inboxes the agent can call from (Discador)
#   preflight  why the "Ligar" button is off, for an inbox and a number or conversation
#   token      access token of an inbox (renewed by the browser before it expires)
#   create     starts an outbound call; the browser then connects with { CallId }
#   index      recent calls of the agent's voice inboxes (ringing=1: calls waiting for an agent)
#   accept     first agent to accept a received call joins it (409 for the others)
#   hangup     ends a live call at Twilio (the call's agent or an administrator)
#   transfer_targets / transfer / decline_transfer
#              passes a live call to another agent of the inbox (TwilioVoice::Transfer)
#   recording  MP3 of the call (part=1: the one after a transfer), also for who can open the conversation; download=1: administrators
class Api::V1::Accounts::TwilioVoiceCallsController < Api::V1::Accounts::BaseController
  include CallRecordingDownload

  RECENT_LIMIT = 50

  before_action :ensure_agent
  before_action -> { require_permission!('call_make') }, only: [:origins, :preflight, :create]
  before_action -> { require_permission!('call_recording') }, only: [:recording]
  before_action :ensure_can_download_recording, only: [:recording]
  before_action :fetch_call, only: [:show, :accept, :hangup, :transfer_targets, :transfer, :decline_transfer]
  before_action :fetch_recorded_call, only: [:recording]
  before_action :fetch_inbox, only: [:preflight, :token, :create]
  before_action :fetch_conversation, only: [:preflight, :create]

  def index
    calls = inbox_calls
    calls = calls.where(inbox_id: params[:inbox_id]) if params[:inbox_id].present?
    calls = waiting_for_agent(calls) if params[:ringing].present?
    calls = calls.includes(:inbox, :contact, :conversation, :agent).order(id: :desc).limit(RECENT_LIMIT)
    render json: { payload: calls.map(&:push_payload) }
  end

  def show
    render json: @call.push_payload
  end

  def origins
    inboxes = voice_inboxes.includes(:channel).order_by_name
    render json: {
      available: Channel::TwilioVoice.available?,
      payload: inboxes.map { |inbox| { id: inbox.id, name: inbox.name, phone_number: inbox.channel.phone_number } }
    }
  end

  def preflight
    render json: { blocked_reason: outbound.blocked_reason, number: outbound.number, live_call: outbound.live_call&.push_payload }
  end

  def token
    render json: token_payload(@inbox)
  end

  def create
    call = outbound.start!
    render json: call.push_payload.merge(token_payload(@inbox))
  rescue TwilioVoice::Outbound::Blocked => e
    render json: { error: e.reason }, status: e.reason == 'not_inbox_member' ? :forbidden : :unprocessable_entity
  end

  def accept
    return render_conflict unless @call.transfer.present? ? transfer_service.accept!(Current.user) : claim_call

    role_scope.join!(@call.conversation)
    render json: @call.push_payload.merge(token_payload(@call.inbox))
  end

  def hangup
    return render json: @call.push_payload unless @call.live?
    return render json: { error: 'not_call_agent' }, status: :forbidden unless can_hang_up?

    end_at_twilio
    TwilioVoice::Notifier.new(@call).updated! if @call.finish!(status: @call.answered_at ? 'completed' : 'missed')
    render json: @call.reload.push_payload
  end

  def transfer_targets
    render json: { payload: transfer_service.targets(Current.user) }
  end

  def transfer
    transfer_service.start!(from: Current.user, to: Current.account.users.find_by(id: params.require(:agent_id)))
    render json: @call.push_payload
  rescue TwilioVoice::Transfer::Blocked => e
    render json: { error: e.reason }, status: :unprocessable_entity
  end

  def decline_transfer
    transfer = @call.transfer
    return render_conflict unless transfer.present? && transfer['to'] == Current.user.id

    # unable=true: the browser could not connect (no microphone), the agent did not refuse it.
    declined = !ActiveModel::Type::Boolean.new.cast(params[:unable])
    transfer_service.give_back!(transfer['id'], declined: declined)
    render json: @call.reload.push_payload
  end

  def recording
    part = params[:part].to_i
    data = TwilioVoice::RecordingReader.new(@call, part: part).read
    send_recording(data, type: 'audio/mpeg', extension: 'mp3', part: (part + 1 if @call.recording_sids.many?))
  rescue TwilioVoice::RecordingFetcher::Error => e
    Rails.logger.warn("[TWILIO_VOICE] recording unavailable call_id=#{@call.id}: #{e.message}")
    head(@call.recording_sid.present? ? :bad_gateway : :not_found)
  end

  private

  def transfer_service
    @transfer_service ||= TwilioVoice::Transfer.new(@call)
  end

  # Received calls still ringing (for this agent, when a menu key rings only a team or a person),
  # plus the ones being transferred to this agent.
  def waiting_for_agent(calls)
    ringing = calls.inbound.ringing_since(Channel::TwilioVoice::RING_SECONDS.max.seconds.ago).ringing_for(Current.user.id)
    ringing.or(calls.merge(TwilioVoiceCall.transfer_ringing.transferring_to(Current.user.id)))
  end

  def ensure_agent
    raise Pundit::NotAuthorizedError unless Current.user.is_a?(User)
  end

  def voice_inboxes
    Current.user.assigned_inboxes.where(channel_type: 'Channel::TwilioVoice')
  end

  def fetch_call
    @call = inbox_calls.find(params[:id])
  end

  def inbox_calls
    role_scope.apply_to_calls(TwilioVoiceCall.where(account_id: Current.account.id, inbox_id: voice_inboxes.select(:id)))
  end

  def role_scope
    @role_scope ||= Conversations::RoleScope.new(Current.account_user)
  end

  # Same rule as the "Ligações" page: agents of the voice inbox, or whoever can open the conversation of the call (teams).
  def fetch_recorded_call
    @call = TwilioVoiceCall.where(account_id: Current.account.id).find(params[:id])
    return if inbox_calls.exists?(id: @call.id)

    raise ActiveRecord::RecordNotFound unless @call.conversation && policy(@call.conversation).show?
  end

  def fetch_inbox
    @inbox = voice_inboxes.find(params.require(:inbox_id))
  end

  # A conversation of an inbox the agent cannot see is a 404, like any other conversation.
  def fetch_conversation
    return if params[:conversation_id].blank?

    conversations = Current.account.conversations.where(inbox_id: Current.user.assigned_inboxes.select(:id))
    @conversation = role_scope.apply(conversations).find_by!(display_id: params[:conversation_id])
  end

  def outbound
    @outbound ||= TwilioVoice::Outbound.new(inbox: @inbox, user: Current.user, to: params[:to], conversation: @conversation)
  end

  def token_payload(inbox)
    { token: inbox.channel.access_token_for(Current.user), identity: Channel::TwilioVoice.identity_for(Current.user, Current.account.id),
      expires_in: Channel::TwilioVoice::ACCESS_TOKEN_TTL }
  end

  # Atomic: only one agent moves a ringing call to `accepting`.
  def claim_call
    claimed = @call.with_lock do
      next false unless @call.inbound? && @call.ringing? && @call.rings_for?(Current.user)

      @call.update!(status: 'accepting', agent: Current.user, details: @call.details.merge('accepted_at' => Time.current.to_i))
    end
    return false unless claimed

    TwilioVoice::Notifier.new(@call).updated!
    TwilioVoice::RingTimeoutJob.set(wait: TwilioVoiceCall::ACCEPT_WINDOW).perform_later(@call.id)
  end

  def can_hang_up?
    [@call.agent_id, @call.expected_agent_id].include?(Current.user.id) || Current.account_user&.administrator?
  end

  def end_at_twilio
    sid = @call.main_call_sid
    return if sid.blank?

    @call.channel.rest_client.calls(sid).update(status: 'completed')
  rescue Twilio::REST::TwilioError => e
    Rails.logger.warn("[TWILIO_VOICE] hang-up failed call_id=#{@call.id}: #{e.message}")
  end

  def render_conflict
    render json: { error: 'call_unavailable', payload: @call.reload.push_payload }, status: :conflict
  end
end
