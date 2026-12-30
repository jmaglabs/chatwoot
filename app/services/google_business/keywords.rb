# The words people searched on Google when this profile showed up, in the last whole months.
# https://developers.google.com/my-business/reference/performance/rest/v1/locations.searchkeywords.impressions.monthly/list
class GoogleBusiness::Keywords
  MONTHS = 3
  SHOWN = 20

  # today: on the clock of the account.
  pattr_initialize :google, :location_name, [:today!]

  # below: Google does not say how many, only that it was less than `count`.
  def payload
    { from: from, to: to, keywords: keywords.sort_by { |word| [word[:below] ? 1 : 0, -word[:count]] }.first(SHOWN) }
  end

  private

  def to
    today.last_month.beginning_of_month
  end

  def from
    to.months_ago(MONTHS - 1)
  end

  def keywords
    counted = Array(google.search_keywords(location_name, from: from, to: to)['searchKeywordsCounts']).grep(Hash)
    counted.filter_map do |word|
      value, threshold = word['insightsValue'].to_h.values_at('value', 'threshold')
      { term: word['searchKeyword'], count: (value || threshold).to_i, below: value.nil? } if word['searchKeyword'].present?
    end
  end
end
