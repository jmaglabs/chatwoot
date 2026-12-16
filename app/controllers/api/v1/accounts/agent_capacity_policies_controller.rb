class Api::V1::Accounts::AgentCapacityPoliciesController < Api::V1::Accounts::BaseController
  before_action :fetch_policy, only: [:show, :update, :destroy]
  before_action -> { check_authorization(AgentCapacityPolicy) }

  def index
    @agent_capacity_policies = AgentCapacityPolicy.where(account: Current.account).includes(:inbox_capacity_limits).order(:id)
  end

  def show; end

  def create
    @agent_capacity_policy = AgentCapacityPolicy.where(account: Current.account).create!(policy_params)
  end

  def update
    @agent_capacity_policy.update!(policy_params)
  end

  def destroy
    @agent_capacity_policy.destroy!
    head :ok
  end

  private

  def fetch_policy
    @agent_capacity_policy = AgentCapacityPolicy.where(account: Current.account).find(params[:id])
  end

  def policy_params
    source = params[:agent_capacity_policy].presence || params
    source.permit(:name, :description, exclusion_rules: [:exclude_older_than_hours, { excluded_labels: [] }])
  end
end
