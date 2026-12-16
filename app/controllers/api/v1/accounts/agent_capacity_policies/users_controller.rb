class Api::V1::Accounts::AgentCapacityPolicies::UsersController < Api::V1::Accounts::BaseController
  before_action :fetch_policy
  before_action -> { check_authorization(AgentCapacityPolicy) }

  def index
    @account_users = @agent_capacity_policy.account_users.includes(:user).order(:id)
  end

  def create
    @account_user = Current.account.account_users.find_by!(user_id: params.require(:user_id))
    @account_user.update!(agent_capacity_policy: @agent_capacity_policy)
  end

  def destroy
    account_user = @agent_capacity_policy.account_users.find_by!(user_id: params[:id])
    account_user.update!(agent_capacity_policy: nil)
    head :ok
  end

  private

  def fetch_policy
    @agent_capacity_policy = AgentCapacityPolicy.where(account: Current.account).find(params[:agent_capacity_policy_id])
  end
end
