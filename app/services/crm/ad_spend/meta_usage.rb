# How much of its limit Meta says we used, from the headers of an answer
# (https://developers.facebook.com/docs/marketing-api/insights/best-practices/
# and https://developers.facebook.com/docs/graph-api/overview/rate-limiting/).
# `percent` is the highest share reported; `wait` is how long Meta asks to wait.
class Crm::AdSpend::MetaUsage
  INSIGHTS = 'x-fb-ads-insights-throttle'.freeze
  AD_ACCOUNT = 'x-ad-account-usage'.freeze
  APP = 'x-app-usage'.freeze
  BUSINESS = 'x-business-use-case-usage'.freeze
  PERCENT_KEYS = %w[app_id_util_pct acc_id_util_pct call_count total_cputime total_time].freeze

  def initialize(headers)
    @headers = (headers || {}).to_h.transform_keys { |key| key.to_s.downcase }
  end

  def percent
    entries.flat_map { |entry| entry.values_at(*PERCENT_KEYS) }.filter_map { |value| Float(value, exception: false) }.max || 0
  end

  def wait
    minutes = entries.filter_map { |entry| Float(entry['estimated_time_to_regain_access'], exception: false) }.max || 0
    seconds = entries.filter_map { |entry| Float(entry['reset_time_duration'], exception: false) }.max || 0
    [minutes.minutes, seconds.seconds].max
  end

  private

  def entries
    @entries ||= [INSIGHTS, AD_ACCOUNT, APP].map { |name| parse(name) } + parse(BUSINESS).values.flatten.grep(Hash)
  end

  def parse(name)
    value = JSON.parse(Array(@headers[name]).first.to_s)
    value.is_a?(Hash) ? value : {}
  rescue JSON::ParserError
    {}
  end
end
