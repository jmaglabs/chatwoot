# Lead mark of one contact. Unmarking keeps the choice: rules do not mark the
# contact again, only a person can.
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

  def destroy
    CrmLeadMark.unmark!(@contact, Current.user)
    show
    render :show
  end
end
