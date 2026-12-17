# Ads ("Anúncios") of the account: one row per ad id that brought a
# conversation, with what came out of it in the chosen period.
class Api::V1::Accounts::Crm::AdsController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :crm_ads
  PERIODS = [7, 30, 90].freeze
  SORTS = { 'recent' => { last_seen_at: :desc, id: :desc }, 'clicks' => { clicks_count: :desc, id: :desc } }.freeze
  PER_PAGE = 25
  RECENT_CLICKS = 20

  before_action :authorize_ads

  def index
    listed = since ? ads.where(last_seen_at: since..) : ads
    @ads = listed.order(SORTS.fetch(params[:sort].to_s, SORTS['recent'])).page(params[:page]).per(PER_PAGE)
    @metrics = metrics_service.by_ad(@ads.map(&:id))
    @totals = metrics_service.totals.merge(ads: listed.count)
  end

  def show
    @ad = ads.find(params[:id])
    @metrics = metrics_service.by_ad([@ad.id]).fetch(@ad.id)
    @daily = metrics_service.daily(@ad, params[:time_zone])
    @clicks = @ad.clicks.includes(:contact, :conversation).order(clicked_at: :desc, id: :desc).limit(RECENT_CLICKS).to_a
    @lead_contact_ids = CrmLeadMark.where(contact_id: @clicks.filter_map(&:contact_id), active: true).pluck(:contact_id).to_set
  end

  private

  def ads
    CrmAd.where(account_id: Current.account.id)
  end

  def since
    days = Integer(params[:days], exception: false)
    @since ||= days.days.ago if PERIODS.include?(days)
  end

  def metrics_service
    @metrics_service ||= Crm::Ads::Metrics.new(Current.account, since: since)
  end

  def authorize_ads
    authorize CrmAd, :"#{action_name}?"
  end
end
