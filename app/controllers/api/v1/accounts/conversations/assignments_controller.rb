class Api::V1::Accounts::Conversations::AssignmentsController < Api::V1::Accounts::Conversations::BaseController
  include ReplyRuleGuard

  before_action -> { require_team_permission!('conversation_assign') }, unless: :taking_for_self?
  before_action :ensure_assignee_change_allowed!, if: -> { params.key?(:assignee_id) || agent_bot_assignment? }
  before_action :ensure_team_change_allowed!, if: -> { params.key?(:team_id) && !params.key?(:assignee_id) && !agent_bot_assignment? }

  before_action :ensure_assignee_reachable!, if: -> { params.key?(:assignee_id) && !agent_bot_assignment? }

  # assigns agent/team to a conversation
  def create
    if params.key?(:assignee_id) || agent_bot_assignment?
      under_lock(:ensure_assignee_change_allowed!) { set_agent }
    elsif params.key?(:team_id)
      under_lock(:ensure_team_change_allowed!) { set_team }
    else
      render json: nil
    end
  end

  private

  # Asked again under the lock: who answers it may have just changed.
  def under_lock(check)
    @conversation.with_lock do
      send(check)
      yield unless performed?
    end
  end

  # Only somebody who can open it gets it: an unknown id never leaves it with nobody.
  def ensure_assignee_reachable!
    assignee_id = params[:assignee_id].to_s
    return if ['', '0'].include?(assignee_id) || @conversation.inbox.assignable_agent?(assignee_id)

    render json: { error: I18n.t('conversations.attendance.errors.not_assignable'), reason: 'not_assignable' },
           status: :unprocessable_content
  end

  # Taking a conversation nobody has, or one whose customer waited too long
  # (Conversations::ReplyRule#idle_takeover?), is not passing it on.
  def taking_for_self?
    return false if agent_bot_assignment? || !Current.user.is_a?(User) || params[:assignee_id].to_i != Current.user.id

    @conversation.assignee_id.nil? || reply_rule.waiting_to_be_taken? || reply_rule.idle_takeover?(params[:assignee_id])
  end

  # With "Só o atribuído responde", only the responsible person (to somebody,
  # never to nobody) or an administrator passes a conversation on.
  def ensure_assignee_change_allowed!
    return if reply_rule.can_change_assignee?(agent_bot_assignment? ? nil : params[:assignee_id])

    refuse_reply(:assignee_change_refused)
  end

  # A team without the responsible person takes the conversation away from them: the dashboard then opens
  # the transfer window (Api::V1::Accounts::Conversations::AttendancesController#transfer).
  def ensure_team_change_allowed!
    return if admin_access_token?
    return refuse_reply(:assignee_change_refused) unless reply_rule.manages?

    refuse_reply(:transfer_needed) if reply_rule.team_takes_away?(requested_team)
  end

  def reply_rule
    @reply_rule ||= Conversations::ReplyRule.new(conversation: @conversation, user: Current.user)
  end

  def set_agent
    resource = Conversations::AssignmentService.new(
      conversation: @conversation,
      assignee_id: params[:assignee_id],
      assignee_type: params[:assignee_type]
    ).perform
    render_agent(resource)
  end

  def render_agent(resource)
    case resource
    when User
      render partial: 'api/v1/models/agent', formats: [:json], locals: { resource: resource }
    when AgentBot
      render partial: 'api/v1/models/agent_bot_slim', formats: [:json], locals: { resource: resource }
    else
      render json: nil
    end
  end

  def set_team
    @conversation.update!(team: requested_team)
    render json: requested_team
  end

  def requested_team
    return unless params[:team_id].to_i.positive?

    @requested_team ||= Current.account.teams.find(params[:team_id].to_i)
  end

  def agent_bot_assignment?
    params[:assignee_type].to_s == 'AgentBot'
  end
end
