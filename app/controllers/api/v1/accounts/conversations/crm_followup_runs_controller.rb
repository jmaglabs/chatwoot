# "Follow-ups" section of the conversation sidebar: the runs of this
# conversation, starting a flow by hand and pausing, resuming or cancelling a
# run. Any person who can see the conversation can use it.
class Api::V1::Accounts::Conversations::CrmFollowupRunsController < Api::V1::Accounts::Conversations::BaseController
  requires_account_module :crm_followups
  include CrmFunnelAccess
  include CrmFollowupRunActions
  include ReplyRuleGuard

  before_action -> { require_permission!('conversation_reply') }, only: [:create]
  before_action :ensure_taken!, only: [:create]

  RUNS_LIMIT = 20

  def index
    @runs = conversation_runs.includes(:flow, :started_by).order(created_at: :desc, id: :desc).limit(RUNS_LIMIT)
    @next_steps = Crm::Followups::NextStep.for_runs(@runs)
    @flows = CrmFollowupFlow.where(account_id: Current.account.id).active.order(:name, :id)
  end

  def create
    flow = CrmFollowupFlow.where(account_id: Current.account.id).find(params.require(:flow_id))
    return render_followup_error(:flow_inactive) unless flow.active?

    @run = Crm::Followups::Starter.start(flow: flow, conversation: @conversation, reason: 'manual', started_by: current_user)
    return render_followup_error(:already_running) if @run.nil?

    render :show, status: :created
  end

  private

  def reachable_runs
    conversation_runs
  end

  def conversation_runs
    CrmFollowupRun.where(account_id: Current.account.id, conversation_id: @conversation.id)
  end
end
