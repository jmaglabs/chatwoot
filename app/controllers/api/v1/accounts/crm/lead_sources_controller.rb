# Lead sources ("Fontes de captação") of the account: administrators only.
class Api::V1::Accounts::Crm::LeadSourcesController < Api::V1::Accounts::Crm::BaseController
  FORM_FIELD_PARAMS = [:key, :kind, :label, :type, :enabled, :required, :form_key, { options: [] }].freeze

  before_action :authorize_lead_sources
  before_action :fetch_lead_source, except: [:index, :create]

  def index
    @lead_sources = lead_sources.ordered.to_a
    @lead_rules = CrmLeadRule.where(account_id: Current.account.id, condition_type: 'lead_source').includes(:funnel)
                             .order(:any_lead_source, :id).to_a
  end

  def show; end

  def create
    @lead_source = lead_sources.new(lead_source_params)
    @lead_source.save!
    render :show, status: :created
  end

  def update
    @lead_source.update!(lead_source_params)
    render :show
  end

  def destroy
    @lead_source.destroy!
    head :ok
  end

  # "Enviar lead de teste": a fictitious lead, logged with the test status.
  def send_test
    result = Crm::LeadSources::Intake.new(@lead_source, {}, remote_ip: request.remote_ip, test: true).perform
    return render json: { message: result.error_message }, status: :unprocessable_entity unless result.ok?

    @event = result.event
    render :event, status: :created
  end

  # "Gerar novo endereço": the old public address stops working at once.
  def regenerate_token
    @lead_source.regenerate_token!
    render :show
  end

  def events
    @events = @lead_source.events.includes(:contact, :task).limit(CrmLeadSourceEvent::RECENT_LIMIT).to_a
  end

  private

  def lead_sources
    CrmLeadSource.where(account_id: Current.account.id)
  end

  def fetch_lead_source
    @lead_source = lead_sources.find(params[:id])
  end

  def authorize_lead_sources
    authorize CrmLeadSource, :"#{action_name}?"
  end

  def lead_source_params
    permitted = params.permit(:name, :active, :require_contact_identity, labels: [], field_mapping: CrmLeadSource::MAPPING_FIELDS,
                                                                       form_fields: FORM_FIELD_PARAMS)
    permitted[:form_fields] = permitted[:form_fields].map(&:to_h) if permitted[:form_fields].is_a?(Array)
    permitted.to_h
  end
end
