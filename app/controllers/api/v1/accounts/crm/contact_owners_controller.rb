# Seller who owns a contact ("Vendedor dono"), addressed by contact_id:
#   GET    show    - the owner (or null); admins also get the people to choose
#   PATCH  update  - set or change the owner (admins)
#   DELETE destroy - remove the owner (admins)
class Api::V1::Accounts::Crm::ContactOwnersController < Api::V1::Accounts::Crm::BaseController
  rescue_from ActiveRecord::RecordInvalid, with: :render_owner_invalid
  before_action :fetch_contact

  def show
    authorize CrmContactOwner, :show?
    render_owner
  end

  def update
    authorize CrmContactOwner, :update?
    user = Current.account.users.find(params.require(:user_id))
    owner = CrmContactOwner.find_or_initialize_by(contact_id: @contact.id)
    owner.update!(account: Current.account, user: user, assigned_by: Current.user)
    render_owner
  end

  def destroy
    authorize CrmContactOwner, :destroy?
    CrmContactOwner.where(account_id: Current.account.id, contact_id: @contact.id).destroy_all
    head :no_content
  end

  private

  def fetch_contact
    @contact = Current.account.contacts.find(params.require(:contact_id))
    authorize @contact, :show?
  end

  def render_owner
    owner = CrmContactOwner.current(Current.account).includes(:user, :assigned_by).find_by(contact_id: @contact.id)
    can_manage = Current.account_user.administrator?
    render json: {
      payload: owner && { user_id: owner.user_id, name: owner.user.name, assigned_by: owner.assigned_by&.name,
                          updated_at: owner.updated_at.to_i },
      meta: { can_manage: can_manage, people: can_manage ? people : [] }
    }
  end

  def people
    Current.account.users.sort_by { |user| user.name.to_s.downcase }.map { |user| { id: user.id, name: user.name } }
  end

  def render_owner_invalid(exception)
    render json: { message: exception.record.errors.map(&:message).uniq.join(' ') }, status: :unprocessable_content
  end
end
