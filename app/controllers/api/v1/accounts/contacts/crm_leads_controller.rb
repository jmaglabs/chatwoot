# Lead mark of one contact, with its situation, temperature and full record.
# Unmarking keeps the choice: rules do not mark the contact again, only a person can.
# GET with details=true also brings the owner, the cards and the history (contact page).
class Api::V1::Accounts::Contacts::CrmLeadsController < Api::V1::Accounts::Contacts::BaseController
  DATE_FIELDS = %w[next_step_at expected_close_on].freeze

  requires_account_module :crm_leads
  before_action { authorize CrmLeadMark }

  def show
    @lead_mark = CrmLeadMark.find_by(contact_id: @contact.id)
    @record_details = record_details if ActiveModel::Type::Boolean.new.cast(params[:details])
  end

  def create
    @lead_mark = CrmLeadMark.mark_manually!(@contact, Current.user)
    render :show
  end

  def update
    @lead_mark = CrmLeadMark.active.find_by(contact_id: @contact.id)
    return render_error('not_a_lead') if @lead_mark.nil?
    return render_error('date_invalid') if invalid_date?

    @lead_mark.transaction { apply_changes }
    render :show
  end

  def destroy
    CrmLeadMark.unmark!(@contact, Current.user)
    show
    render :show
  end

  private

  def apply_changes
    @lead_mark.change_status!(params[:status].to_s, user: Current.user, **lost_reason) if params.key?(:status)
    @lead_mark.change_temperature!(params[:temperature].to_s, user: Current.user) if params.key?(:temperature)
    @lead_mark.update_record!(record_params) if record_params.present?
  end

  def lost_reason
    { lost_reason: params[:lost_reason].to_s, lost_reason_text: params[:lost_reason_text].to_s }
  end

  def record_params
    @record_params ||= params.permit(*CrmLeadMark::RECORD_FIELDS).to_h
  end

  # An unreadable date would be saved as empty without a word.
  def invalid_date?
    DATE_FIELDS.any? do |field|
      value = record_params[field]
      value.present? && CrmLeadMark.type_for_attribute(field).cast(value).nil?
    end
  end

  def record_details
    Crm::Leads::RecordDetails.new(
      contact: @contact,
      funnels: CrmFunnelPolicy::Scope.new(pundit_user, CrmFunnel.where(account_id: Current.account.id)).resolve
    )
  end

  def render_error(key)
    render json: { message: I18n.t("crm_leads.errors.#{key}") }, status: :unprocessable_entity
  end
end
