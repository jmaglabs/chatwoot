# Leads page: `leads=true` on the contacts lists (index, search and filter)
# keeps only the contacts marked as leads and adds the mark, the owner and the
# value of the open cards to each one. lead_status, lead_temperature, lead_origin
# and lead_next_step narrow the list (ContactListFinder).
module CrmLeadsList
  extend ActiveSupport::Concern

  included do
    before_action :set_leads_view
    sort_on :lead_marked_at, internal_name: :order_on_lead_marked_at, type: :scope, scope_params: [:direction]
    sort_on :lead_status_changed_at, internal_name: :order_on_lead_status_changed_at, type: :scope, scope_params: [:direction]
    sort_on :lead_next_step_at, internal_name: :order_on_lead_next_step_at, type: :scope, scope_params: [:direction]
    helper_method :lead_list_details
  end

  private

  def set_leads_view
    @leads_view = ActiveModel::Type::Boolean.new.cast(params[:leads]) || false
  end

  # The marked contacts on the leads page, or the given ones elsewhere.
  def leads_or(contacts)
    @leads_view ? Current.account.contacts.marked_as_lead : contacts
  end

  def lead_list_details
    @lead_list_details ||= Crm::Leads::ListDetails.new(
      account: Current.account, contact_ids: @contacts.map(&:id),
      funnels: CrmFunnelPolicy::Scope.new(pundit_user, CrmFunnel.where(account_id: Current.account.id)).resolve
    )
  end

  def with_lead_mark(contacts)
    @leads_view ? contacts.includes(crm_lead_mark: [:rule, :lead_source, :marked_by]) : contacts
  end
end
