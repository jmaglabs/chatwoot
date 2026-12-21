# "Funis" section of the conversation sidebar: the cards of this conversation
# in the funnels the user can see, and adding the conversation to a funnel.
class Api::V1::Accounts::Conversations::CrmTasksController < Api::V1::Accounts::Conversations::BaseController
  requires_account_module :crm_funnels
  include CrmFunnelAccess

  def index
    @funnels = visible_funnels.includes(:stages).order(:name, :id).to_a
    @tasks = CrmTask.where(conversation_id: @conversation.id, funnel_id: @funnels.map(&:id))
                    .includes(:stage, :conversation, :contact, :created_by, :assignee).order(:created_at)
  end

  def create
    funnel = visible_funnels.find(params.require(:funnel_id))
    authorize CrmTask
    stage = funnel.stages.find(params.require(:stage_id))
    @task = funnel.tasks.new(account_id: funnel.account_id, conversation: @conversation, created_by: current_user,
                             title: Crm::Funnels::TaskTitle.for(@conversation))
    @task.place!(stage, 0)
    render 'api/v1/accounts/crm/tasks/show', status: :created
  end
end
