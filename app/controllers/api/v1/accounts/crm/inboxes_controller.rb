class Api::V1::Accounts::Crm::InboxesController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :crm_funnels
  before_action :authorize_funnel_management

  def show
    @inboxes = funnel.inboxes.order(:name)
  end

  def update
    inbox_ids = id_list_param(:inbox_ids)
    return render_crm_error(:inbox_not_in_account) if Current.account.inboxes.where(id: inbox_ids).count != inbox_ids.size

    replace_funnel_links(funnel.funnel_inboxes, :inbox_id, inbox_ids)
    @inboxes = funnel.inboxes.reload.order(:name)
    render :show
  end
end
