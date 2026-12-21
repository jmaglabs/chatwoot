# "Do not send automated messages" mark of one contact.
# Every account member can see and add it (to honor a customer's request);
# only administrators can remove it (CrmContactOptOutPolicy). Also tells when the
# customer asked on WhatsApp to stop marketing, which only the customer can undo.
class Api::V1::Accounts::Contacts::CrmOptOutsController < Api::V1::Accounts::Contacts::BaseController
  before_action do
    authorize CrmContactOptOut
    @can_remove = policy(CrmContactOptOut).destroy?
    @marketing_opt_out = WhatsappMarketingPreference.opted_out.where(account_id: Current.account.id, contact_id: @contact.id)
                                                    .order(changed_at: :desc).first
  end

  def show
    @opt_out = CrmContactOptOut.find_by(account_id: Current.account.id, contact_id: @contact.id)
  end

  # Idempotent: 201 when marked now, 200 when it was already marked.
  def create
    reason = authenticate_by_access_token? ? 'api' : 'manual'
    @opt_out = CrmContactOptOut.mark!(@contact, reason: reason, created_by: Current.user)
    render :show, status: @opt_out.previously_new_record? ? :created : :ok
  end

  def destroy
    CrmContactOptOut.remove!(@contact)
    @opt_out = nil
    render :show
  end

  private

  # Who talks to the customer must be able to honor the request.
  def required_permission
    :show?
  end
end
