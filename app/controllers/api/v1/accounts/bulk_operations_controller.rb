# Bulk actions on the contacts and companies lists, in two steps:
#   POST selection: freezes the marked rows (ids) or everything in the filters, and
#     answers how many items it has and what a deletion takes along;
#   POST create: runs one action on that selection in the background;
#   GET show: how far it got and what could not be done.
class Api::V1::Accounts::BulkOperationsController < Api::V1::Accounts::BaseController
  include DataExportCapacity

  wrap_parameters format: []

  # The export has its own background job, the other actions run in ProcessJob.
  ACTIONS = { 'Contact' => BulkOperations::ItemAction::ACTIONS['Contact'] + ['export'],
              'Company' => BulkOperations::ItemAction::ACTIONS['Company'] }.freeze
  ACTION_POLICIES = { 'delete' => :destroy?, 'export' => :export? }.freeze

  before_action :check_type, only: :selection

  rescue_from BulkOperations::Selection::Expired, with: -> { render_error(:selection_expired, :gone) }
  rescue_from ActivitySituation::UnknownSituation, with: -> { render_error(:unknown_situation) }
  rescue_from CustomExceptions::CustomFilter::InvalidAttribute, CustomExceptions::CustomFilter::InvalidOperator,
              CustomExceptions::CustomFilter::InvalidQueryOperator, CustomExceptions::CustomFilter::InvalidValue,
              with: ->(error) { render_could_not_create_error(error.message) }

  def selection
    selection = BulkOperations::Selection.create!(account: Current.account, user: Current.user, type: params[:type],
                                                  ids: selected_ids, filters: selected_filters)
    render json: { id: selection.id, count: selection.count, **selection.related_counts }
  end

  def show
    operation = BulkOperations::Operation.find(Current.account, params[:id])
    return head :not_found unless operation && operation.user_id == Current.user.id

    render_operation(operation)
  end

  def create
    selection = BulkOperations::Selection.find!(account: Current.account, user: Current.user, id: params[:selection_id])
    authorize(selection.type.constantize, ACTION_POLICIES.fetch(action, :update?))
    problem = problem_with(selection)
    return render_error(problem) if problem

    selection.claim!
    action == 'export' ? export(selection) : run(selection)
  end

  private

  def check_type
    return render_error(:unknown_type) unless BulkOperations::Selection::TYPES.include?(params[:type])

    authorize(params[:type].constantize, :index?)
    render_error(:companies_disabled, :forbidden) if params[:type] == 'Company' && !Current.account.feature_enabled?('companies')
  end

  def action
    params[:action_name].to_s
  end

  def labels_action?
    action.end_with?('_labels')
  end

  def lead_action?
    BulkOperations::ItemAction::LEAD_ACTIONS.include?(action)
  end

  # What a lead action writes: the status or temperature, and why it was lost.
  def lead_values
    params.permit(:value, :lost_reason, :lost_reason_text).to_h.transform_values(&:to_s)
  end

  def problem_with_lead_action
    return :unknown_action unless AccountModules.enabled?(Current.account, 'crm_leads')

    sample = CrmLeadMark.new(status: 'new')
    if action == 'set_lead_status'
      sample.assign_attributes(status: lead_values['value'], **lead_values.slice('lost_reason', 'lost_reason_text'))
    else
      sample.temperature = lead_values['value'].presence
    end
    sample.validate
    :invalid_lead_value if sample.errors.attribute_names.intersect?(%i[status temperature lost_reason lost_reason_text])
  end

  # Before a deletion, the person saw this exact quantity in the confirmation.
  def confirmed?(selection)
    action != 'delete' || params[:confirm_count].to_s == selection.count.to_s
  end

  def selected_ids
    Array(params[:ids]).map(&:to_i) if params.key?(:ids)
  end

  def selected_filters
    params.permit(filters: {}).fetch(:filters, {})
  end

  def labels
    @labels ||= Array(params[:labels]).map(&:to_s).compact_blank
  end

  def problem_with(selection)
    return :unknown_action unless ACTIONS.fetch(selection.type).include?(action)
    return :empty_selection if selection.count.zero?
    return problem_with_lead_action if lead_action?
    return :wrong_count unless confirmed?(selection)

    :labels_missing if labels_action? && labels.empty?
  end

  def run(selection)
    operation = BulkOperations::Operation.create!(account: Current.account, user: Current.user, selection: selection, action: action,
                                                  labels: labels, lead_values: lead_values)
    BulkOperations::ProcessJob.perform_later(Current.account, operation.id)
    render_operation(operation)
  end

  def export(selection)
    DataExports::CreationService.new(account: Current.account, initiated_by: Current.user, options: { contact_ids: selection.item_ids }).perform
    head :ok
  end

  def render_operation(operation)
    render json: {
      id: operation.id, type: operation.type, action_name: operation.action, finished: operation.finished?,
      total: operation.total, processed: operation.processed, succeeded: operation.succeeded,
      failure_counts: operation.failure_counts, failures: operation.failures
    }
  end

  def render_error(code, status = :unprocessable_entity)
    render json: { error: code }, status: status
  end
end
