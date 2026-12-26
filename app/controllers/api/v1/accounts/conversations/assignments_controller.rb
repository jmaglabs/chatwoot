class Api::V1::Accounts::Conversations::AssignmentsController < Api::V1::Accounts::Conversations::BaseController
  before_action -> { require_team_permission!('conversation_assign') }, unless: :taking_for_self?
  before_action :ensure_assignee_change_allowed!, if: -> { params.key?(:assignee_id) || agent_bot_assignment? }

  # assigns agent/team to a conversation
  def create
    if params.key?(:assignee_id) || agent_bot_assignment?
      set_agent
    elsif params.key?(:team_id)
      set_team
    else
      render json: nil
    end
  end

  private

  # Taking a conversation nobody has, or one whose customer waited too long
  # (Conversations::ReplyRule#idle_takeover?), is not passing it on.
  def taking_for_self?
    return false if agent_bot_assignment? || !Current.user.is_a?(User) || params[:assignee_id].to_i != Current.user.id

    @conversation.assignee_id.nil? || reply_rule.waiting_to_be_taken? || reply_rule.idle_takeover?(params[:assignee_id])
  end

  # With "Só o atribuído responde", only the assignee or an administrator
  # passes a conversation on; the others wait for it or for the idle time.
  def ensure_assignee_change_allowed!
    return if reply_rule.can_change_assignee?(agent_bot_assignment? ? nil : params[:assignee_id])

    render json: { error: I18n.t('conversations.reply_rule.assignee_change_refused', name: @conversation.assignee&.name.to_s) },
           status: :forbidden
  end

  def reply_rule
    @reply_rule ||= Conversations::ReplyRule.new(conversation: @conversation, user: Current.user)
  end

  def set_agent
    previous = @conversation.assignee
    waiting_since = @conversation.waiting_since
    takeover = !agent_bot_assignment? && reply_rule.idle_takeover?(params[:assignee_id])
    resource = Conversations::AssignmentService.new(
      conversation: @conversation,
      assignee_id: params[:assignee_id],
      assignee_type: params[:assignee_type]
    ).perform
    record_takeover(previous, waiting_since) if takeover && resource == Current.user

    render_agent(resource)
  end

  def record_takeover(previous, waiting_since)
    Conversations::IdleTakeover.new(conversation: @conversation, user: Current.user, previous: previous, waiting_since: waiting_since).record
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
    team_id = params[:team_id].to_i
    @team = team_id.positive? ? Current.account.teams.find(team_id) : nil
    @conversation.with_lock do
      @conversation.update!(team: @team)
    end
    render json: @team
  end

  def agent_bot_assignment?
    params[:assignee_type].to_s == 'AgentBot'
  end
end
