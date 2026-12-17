# Follow-up flows of the account. Everybody of the account reads them; only
# administrators write. Flows of other accounts are a 404.
class Api::V1::Accounts::Crm::FollowupFlowsController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :crm_followups
  RUNS_LIMIT = 50

  rescue_from ActiveRecord::RecordInvalid, with: :render_flow_invalid

  before_action :fetch_flow, except: [:index, :create]

  def index
    authorize CrmFollowupFlow
    @flows = account_flows.includes(:created_by).order(:name, :id).to_a
    @active_run_counts = CrmFollowupRun.active.where(flow_id: @flows.map(&:id)).group(:flow_id).count
  end

  def show
    authorize @flow
  end

  def create
    authorize CrmFollowupFlow
    @flow = account_flows.new(flow_params.merge(created_by: current_user))
    @flow.save!
    render :show, status: :created
  end

  def update
    authorize @flow
    @flow.update!(flow_params)
    render :show
  end

  def destroy
    authorize @flow
    @flow.destroy!
    head :ok
  end

  def duplicate
    authorize @flow
    @flow = account_flows.create!(
      name: copy_name(@flow.name), description: @flow.description, trigger_type: @flow.trigger_type,
      trigger_config: @flow.trigger_config, steps: @flow.steps, stop_on_reply: @flow.stop_on_reply,
      active: false, created_by: current_user
    )
    render :show, status: :created
  end

  def runs
    authorize @flow
    @runs = @flow.runs.includes(:events, :started_by, conversation: :contact).order(created_at: :desc, id: :desc).limit(RUNS_LIMIT)
  end

  private

  def account_flows
    CrmFollowupFlow.where(account_id: Current.account.id)
  end

  def fetch_flow
    @flow = account_flows.find(params[:id])
  end

  def flow_params
    permitted = params.permit(:name, :description, :trigger_type, :stop_on_reply, :active).to_h
    raw = params.to_unsafe_h
    permitted[:trigger_config] = plain_json(raw[:trigger_config]) || {} if raw.key?(:trigger_config)
    permitted[:steps] = plain_json(raw[:steps]) || [] if raw.key?(:steps)
    permitted
  end

  # Request params as plain JSON (string keys, no Rails wrappers).
  def plain_json(value)
    value.respond_to?(:as_json) ? value.as_json : value
  end

  def copy_name(name)
    1.step do |number|
      suffix = I18n.t('crm_followups.copy_suffix', number: number > 1 ? " #{number}" : '')
      candidate = "#{name.to_s.first(CrmFollowupFlow::NAME_MAX - suffix.length - 1)} #{suffix}"
      return candidate unless account_flows.exists?(['lower(name) = ?', candidate.downcase])
    end
  end

  def render_flow_invalid(exception)
    record = exception.record
    errors = record.errors
    render json: {
      message: errors.map(&:message).uniq.join(' '),
      attributes: errors.attribute_names,
      field_errors: errors.to_hash.transform_values(&:uniq),
      step_errors: record.respond_to?(:step_errors) ? record.step_errors : []
    }, status: :unprocessable_entity
  end
end
