# AI agents of the account, the inboxes where they answer and the agents each
# one may pass a conversation to (route_agent_ids). Agents have no on/off
# switch: an agent acts where it is linked. Administrators only.
class Api::V1::Accounts::Crm::AiAgentsController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :ai_agents
  PERMITTED = %i[name role provider model routing_description instructions knowledge handoff_team_id handoff_assignee_id handoff_message
                 max_replies_per_conversation].freeze

  rescue_from ActiveRecord::RecordInvalid, with: :render_agent_invalid
  before_action :fetch_agent, only: %i[show update destroy]

  def index
    authorize CrmAiAgent, :index?
    @agents = agent_scope.order(:name, :id)
  end

  def show
    authorize @agent
  end

  def create
    authorize CrmAiAgent, :create?
    @agent = CrmAiAgent.new(account: Current.account)
    save_agent
    render :show, status: :created
  end

  def update
    authorize @agent
    save_agent
    render :show
  end

  def destroy
    authorize @agent
    @agent.destroy!
    head :no_content
  end

  private

  def agent_scope
    CrmAiAgent.where(account_id: Current.account.id).includes(:inboxes, :route_targets, :handoff_team, :handoff_assignee)
  end

  def fetch_agent
    @agent = agent_scope.find(params[:id])
  end

  def save_agent
    CrmAiAgent.transaction do
      @agent.assign_attributes(agent_params)
      @agent.save!
      replace_inboxes if params.key?(:inbox_ids)
      replace_routes if params.key?(:route_agent_ids)
    end
    @agent.reload
  end

  def agent_params
    attrs = params.permit(*PERMITTED).to_h
    attrs[:capabilities] = Array(params[:capabilities]).map(&:to_s) if params.key?(:capabilities)
    attrs
  end

  def replace_inboxes
    ids = id_list_param(:inbox_ids)
    raise_invalid(:inbox_ids, 'invalid_inbox') if Current.account.inboxes.where(id: ids).count != ids.size

    links = @agent.crm_ai_agent_inboxes
    links.where.not(inbox_id: ids).destroy_all
    (ids - links.pluck(:inbox_id)).each { |id| links.create!(inbox_id: id) }
  end

  def replace_routes
    ids = id_list_param(:route_agent_ids)
    valid = CrmAiAgent.where(account_id: Current.account.id, id: ids).where.not(id: @agent.id).count == ids.size
    raise_invalid(:route_agent_ids, 'route_invalid') unless valid

    routes = @agent.routes
    routes.where.not(target_agent_id: ids).destroy_all
    (ids - routes.pluck(:target_agent_id)).each { |id| routes.create!(target_agent_id: id) }
  end

  def raise_invalid(attribute, key)
    @agent.errors.add(attribute, I18n.t("crm_ai_agents.errors.#{key}"))
    raise ActiveRecord::RecordInvalid, @agent
  end

  def render_agent_invalid(exception)
    errors = exception.record.errors
    render json: { message: errors.map(&:message).uniq.join(' '), attributes: errors.attribute_names }, status: :unprocessable_entity
  end
end
