# Leads page: `leads=true` on the contacts lists (index, search and filter)
# keeps only the contacts marked as leads and adds the mark to each one.
module CrmLeadsList
  extend ActiveSupport::Concern

  included do
    before_action :set_leads_view
    sort_on :lead_marked_at, internal_name: :order_on_lead_marked_at, type: :scope, scope_params: [:direction]
  end

  private

  def set_leads_view
    @leads_view = ActiveModel::Type::Boolean.new.cast(params[:leads]) || false
  end

  # The marked contacts on the leads page, or the given ones elsewhere.
  def leads_or(contacts)
    @leads_view ? Current.account.contacts.marked_as_lead : contacts
  end

  def with_lead_mark(contacts)
    @leads_view ? contacts.includes(crm_lead_mark: [:rule, :lead_source, :marked_by]) : contacts
  end
end
