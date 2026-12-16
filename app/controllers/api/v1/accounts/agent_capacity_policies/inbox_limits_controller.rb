class Api::V1::Accounts::AgentCapacityPolicies::InboxLimitsController < Api::V1::Accounts::BaseController
  before_action :fetch_policy
  before_action :fetch_limit, only: [:update, :destroy]
  before_action -> { check_authorization(AgentCapacityPolicy) }

  def create
    inbox = Current.account.inboxes.find(params.require(:inbox_id))
    @inbox_limit = @agent_capacity_policy.inbox_capacity_limits.create!(inbox: inbox, conversation_limit: params[:conversation_limit])
  end

  def update
    @inbox_limit.update!(conversation_limit: params.require(:conversation_limit))
  end

  def destroy
    @inbox_limit.destroy!
    head :ok
  end

  private

  def fetch_policy
    @agent_capacity_policy = AgentCapacityPolicy.where(account: Current.account).find(params[:agent_capacity_policy_id])
  end

  def fetch_limit
    @inbox_limit = @agent_capacity_policy.inbox_capacity_limits.find(params[:id])
  end
end
