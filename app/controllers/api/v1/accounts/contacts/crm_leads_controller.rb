# Lead mark of one contact, with its situation and temperature. Unmarking keeps
# the choice: rules do not mark the contact again, only a person can.
class Api::V1::Accounts::Contacts::CrmLeadsController < Api::V1::Accounts::Contacts::BaseController
  requires_account_module :crm_leads
  before_action { authorize CrmLeadMark }

  def show
    @lead_mark = CrmLeadMark.find_by(contact_id: @contact.id)
  end

  def create
    @lead_mark = CrmLeadMark.mark_manually!(@contact, Current.user)
    render :show
  end

  def update
    @lead_mark = CrmLeadMark.active.find_by(contact_id: @contact.id)
    return render json: { message: I18n.t('crm_leads.errors.not_a_lead') }, status: :unprocessable_entity if @lead_mark.nil?

    @lead_mark.transaction do
      @lead_mark.change_status!(params[:status].to_s, user: Current.user, **lost_reason) if params.key?(:status)
      @lead_mark.change_temperature!(params[:temperature].to_s, user: Current.user) if params.key?(:temperature)
    end
    render :show
  end

  def destroy
    CrmLeadMark.unmark!(@contact, Current.user)
    show
    render :show
  end

  private

  def lost_reason
    { lost_reason: params[:lost_reason].to_s, lost_reason_text: params[:lost_reason_text].to_s }
  end
end
