# The ads, for the administrators: the conversations that came from an ad, with or without an ad account, and what the
# ads cost when an ad account is connected (the numbers of the report of "Anúncios", Crm::Ads::Report, in its first
# currency). nil while the account has neither an ad account nor a conversation from an ad in the two periods.
#
#   conversations   conversations opened from an ad, whatever the ad
#   daily           conversations and spend per day
#   connected       whether there is an ad account; the rest only comes with one
#   currency, currencies
#                   the currency of the numbers, and all the ones of the ad accounts
#   spend, impressions, clicks
#                   of the ads of the ad accounts
#   linked_conversations, cost_per_conversation
#                   conversations that came from those ads, and what each one cost
class Social::Overview::Ads
  COLUMN = 'crm_ad_clicks.clicked_at'.freeze
  MONEY = { spend: :spend, impressions: :impressions, clicks: :clicks, linked_conversations: :conversations,
            cost_per_conversation: :cost_per_conversation }.freeze

  def initialize(scope, span)
    @scope = scope
    @span = span
  end

  def perform
    conversations = @span.compare(clicks, COLUMN, conversations: ['COUNT(*)'])[:conversations]
    return if !connected? && conversations.values.all?(&:zero?)

    { conversations: conversations, connected: connected?, daily: daily, **money }
  end

  private

  def account
    @scope.account
  end

  def clicks
    CrmAdClick.where(account_id: account.id)
  end

  def connected?
    @scope.ad_accounts.any?
  end

  def reports
    @reports ||= [@span.current, @span.previous].map { |period| Crm::Ads::Report.new(account: account, period: period, sales: false) }
  end

  def money
    return {} unless connected?

    value, previous = reports.map(&:traffic_summary)
    { **value.slice(:currency, :currencies), **MONEY.transform_values { |name| { value: value[name], previous: previous[name] } } }
  end

  def daily
    opened = clicks.where(clicked_at: @span.current.times).group(@span.day(COLUMN)).count
    spent = connected? ? reports.first.spend_by_day : {}
    @span.current.dates.map { |date| { date: date.iso8601, conversations: opened.fetch(date, 0), spend: spent.fetch(date, 0) } }
  end
end
