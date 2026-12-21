# Open leads that already have a card in a won stage. They came before the
# situations existed: an administrator sees how many and decides to make them
# customers.
class Crm::Leads::WonCardLeads
  def initialize(account)
    @account = account
  end

  def marks
    CrmLeadMark.active.open_leads.where(account_id: @account.id, contact_id: won_cards.select(:contact_id))
  end

  delegate :count, to: :marks

  def convert_all(user)
    return unless AccountModules.enabled?(@account, 'crm_leads')

    marks.find_each do |mark|
      card = won_cards.where(contact_id: mark.contact_id).order(:closed_at, :id).first
      mark.change_status!('customer', user: user, task: card) if card
    end
  end

  private

  def won_cards
    CrmTask.won.where(account_id: @account.id).where.not(contact_id: nil)
  end
end
