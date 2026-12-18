# What the AI agents did (CrmAiRun), newest first. Administrators only.
# Filters: failures=true, agent_id and days (1, 7, 30 or 90).
class Api::V1::Accounts::Crm::AiRunsController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :ai_agents
  PER_PAGE = 25
  MAX_PAGE = 1_000
  PERIODS = [1, 7, 30, 90].freeze

  before_action { authorize CrmAiRun }

  def index
    @page = params[:page].to_i.clamp(1, MAX_PAGE)
    rows = filtered_runs.recent_first.offset((@page - 1) * PER_PAGE).limit(PER_PAGE + 1).to_a
    @next_page = @page + 1 if rows.size > PER_PAGE && @page < MAX_PAGE
    @runs = rows.first(PER_PAGE)
    @deliveries = Crm::AiAgents::RunDeliveries.new(@runs)
  end

  def show
    @run = account_runs.find(params[:id])
    @deliveries = Crm::AiAgents::RunDeliveries.new([@run])
  end

  private

  def account_runs
    CrmAiRun.where(account_id: Current.account.id).includes(:crm_ai_agent, conversation: [:contact, :inbox])
  end

  def filtered_runs
    rows = account_runs
    rows = rows.where(crm_ai_agent_id: params[:agent_id]) if params[:agent_id].present?
    rows = rows.where(created_at: params[:days].to_i.days.ago..) if PERIODS.include?(params[:days].to_i)
    params[:failures] == 'true' ? rows.with_failure : rows
  end
end
