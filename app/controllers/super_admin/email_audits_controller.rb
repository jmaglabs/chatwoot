# Super Admin > Monitor > Email audit: the emails sent by the platform itself. Read only.
class SuperAdmin::EmailAuditsController < SuperAdmin::ApplicationController
  PERIODS = { '1' => 1.day, '7' => 7.days, '15' => 15.days }.freeze

  def index
    @filters = filters
    @emails = filtered.order(id: :desc).page(params[:page]).per(50)
    @account_names = Account.where(id: @emails.filter_map(&:account_id).uniq).pluck(:id, :name).to_h
  end

  def show
    @email = recorded.find(params[:id])
    @account_name = Account.find_by(id: @email.account_id)&.name
  end

  private

  def recorded
    PlatformEmailDelivery.where(created_at: Internal::PrunePlatformEmailDeliveriesJob::RETENTION.ago..)
  end

  def filters
    {
      kind: params[:kind].presence_in(PlatformEmails::Catalog::KINDS),
      state: params[:state].presence_in(PlatformEmailDelivery.states.keys),
      period: params[:period].presence_in(PERIODS.keys),
      recipient: params[:recipient].to_s.strip.first(255).presence
    }.compact
  end

  def filtered
    scope = recorded.where(@filters.slice(:kind, :state))
    scope = scope.where(created_at: PERIODS[@filters[:period]].ago..) if @filters[:period]
    return scope unless @filters[:recipient]

    scope.where('recipients ILIKE ?', "%#{PlatformEmailDelivery.sanitize_sql_like(@filters[:recipient])}%")
  end
end
