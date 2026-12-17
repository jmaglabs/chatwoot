class Api::V1::Accounts::Crm::MembersController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :crm_funnels
  before_action :authorize_funnel_management

  def show
    @users = funnel.members.order(:name)
  end

  def update
    user_ids = id_list_param(:user_ids)
    return render_crm_error(:member_not_in_account) if Current.account.users.where(id: user_ids).count != user_ids.size

    replace_funnel_links(funnel.funnel_members, :user_id, user_ids)
    @users = funnel.members.reload.order(:name)
    render :show
  end
end
