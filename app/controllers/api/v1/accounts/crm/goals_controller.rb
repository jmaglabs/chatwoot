# CRM > Metas. `month` is "YYYY-MM" (default: the current month in the account
# timezone); `funnel_id` blank means every funnel. Agents get only their own
# goals and the team goals; administrators create, edit and delete them.
class Api::V1::Accounts::Crm::GoalsController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :crm_funnels

  class InvalidGoalParam < StandardError; end

  rescue_from InvalidGoalParam, with: :render_invalid_goal_param
  # Two saves of the same goal at once: the second one trips the unique index.
  rescue_from ActiveRecord::RecordNotUnique, with: :render_goal_taken

  before_action :set_goal, only: [:update, :destroy]

  def index
    authorize :crm_goal, :index?
    goals = account_goals.for_month(month_param).includes(:funnel, :user).order(:id)
    goals = goals.where(user_id: [nil, current_user.id], funnel_id: [nil, *visible_funnels.ids]) unless administrator?
    render json: { month: month_param.strftime('%Y-%m'), goals: goals.map(&:as_json_data) }
  end

  def progress
    authorize :crm_goal, :progress?
    render json: Crm::Goals::ProgressService.new(
      account: Current.account, month: month_param, funnel: funnel_param,
      only_user: administrator? ? nil : current_user,
      funnel_ids: administrator? ? nil : visible_funnels.ids
    ).perform
  end

  def create
    authorize :crm_goal, :create?
    goal = account_goals.new(created_by: current_user)
    assign_goal_attributes(goal)
    goal.save!
    render json: goal.as_json_data, status: :created
  end

  def update
    authorize :crm_goal, :update?
    assign_goal_attributes(@goal)
    @goal.save!
    render json: @goal.as_json_data
  end

  def destroy
    authorize :crm_goal, :destroy?
    @goal.destroy!
    head :ok
  end

  private

  def account_goals
    CrmGoal.where(account_id: Current.account.id)
  end

  def set_goal
    @goal = account_goals.find(params[:id])
  end

  def administrator?
    Current.account_user&.administrator?
  end

  def assign_goal_attributes(goal)
    goal.metric = params[:metric].to_s if params.key?(:metric)
    goal.target = target_param if params.key?(:target)
    assign_goal_scope(goal)
  end

  # Who (seller or team), where (funnel or all) and when (month).
  def assign_goal_scope(goal)
    goal.user_id = params[:user_id].presence if params.key?(:user_id)
    goal.funnel = funnel_param if params.key?(:funnel_id)
    goal.period_start = month_param if params.key?(:month) || goal.new_record?
  end

  def target_param
    Integer(params[:target].to_s, 10)
  rescue ArgumentError, TypeError
    raise InvalidGoalParam, 'target_invalid'
  end

  def funnel_param
    return if params[:funnel_id].blank?

    visible_funnels.find(params[:funnel_id])
  end

  def month_param
    @month_param ||= if params[:month].blank?
                       Time.current.in_time_zone(CrmGoal.timezone_for(Current.account)).to_date.beginning_of_month
                     else
                       CrmGoal.parse_month(params[:month]) || raise(InvalidGoalParam, 'month_invalid')
                     end
  end

  def render_invalid_goal_param(error)
    render json: { message: CrmGoal.error_text(error.message) }, status: :unprocessable_entity
  end

  def render_goal_taken
    render json: { message: CrmGoal.error_text(:goal_taken) }, status: :unprocessable_entity
  end
end
