class Api::V1::Accounts::Contacts::BaseController < Api::V1::Accounts::BaseController
  before_action :ensure_contact

  private

  def ensure_contact
    @contact = Current.account.contacts.find(params[:contact_id])
    authorize @contact, required_permission
  end

  def required_permission
    request.get? ? :show? : :update?
  end
end
