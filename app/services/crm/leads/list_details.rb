# What the leads page shows besides the contact and its mark: the owner and the
# value of the open cards, for one page of contacts. Only cards of the funnels
# the person can see are added up.
class Crm::Leads::ListDetails
  def initialize(account:, funnels:, contact_ids:)
    @account = account
    @funnels = funnels
    @contact_ids = contact_ids
  end

  def owner(contact)
    owners[contact.id]&.user
  end

  # nil when no visible open card has a value.
  def open_value_cents(contact)
    open_values[contact.id]
  end

  private

  def owners
    @owners ||= CrmContactOwner.current(@account).where(contact_id: @contact_ids).includes(:user).index_by(&:contact_id)
  end

  def open_values
    @open_values ||= if AccountModules.enabled?(@account, 'crm_funnels')
                       CrmTask.open_tasks.where(funnel_id: @funnels.select(:id), contact_id: @contact_ids)
                              .where.not(value_cents: nil).group(:contact_id).sum(:value_cents)
                     else
                       {}
                     end
  end
end
