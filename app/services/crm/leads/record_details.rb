# What the lead record on the contact page shows besides the mark: the owner,
# the cards of the contact in the funnels the person can see (open, won and
# lost, with their values) and the latest changes of situation and temperature.
class Crm::Leads::RecordDetails
  CARDS_LIMIT = 20
  HISTORY_LIMIT = 30

  def initialize(contact:, funnels:)
    @contact = contact
    @account = contact.account
    @funnels = funnels
  end

  def owner
    CrmContactOwner.current(@account).find_by(contact_id: @contact.id)&.user
  end

  def cards
    return CrmTask.none unless AccountModules.enabled?(@account, 'crm_funnels')

    CrmTask.where(account_id: @account.id, contact_id: @contact.id, funnel_id: @funnels.select(:id))
           .includes(:funnel, :stage).order(Arel.sql('crm_tasks.closed_at IS NOT NULL'), updated_at: :desc)
           .limit(CARDS_LIMIT)
  end

  # Values of all the visible cards, not only the ones listed.
  def totals
    scope = cards.unscope(:order, :limit, :includes).joins(:stage).where.not(value_cents: nil)
    sums = scope.group('crm_funnel_stages.kind').sum(:value_cents)
                .transform_keys { |kind| kind.is_a?(Integer) ? CrmFunnelStage.kinds.key(kind) : kind.to_s }
    { open: sums.fetch('open', 0), won: sums.fetch('won', 0) }
  end

  def history
    @contact.crm_lead_changes.where(account_id: @account.id).includes(:user, :task)
            .order(changed_at: :desc, id: :desc).limit(HISTORY_LIMIT)
  end
end
