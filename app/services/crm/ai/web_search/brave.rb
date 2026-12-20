# Brave Search: web search (GET /res/v1/web/search). It does not read pages.
# https://api-dashboard.search.brave.com/app/documentation/web-search/get-started
class Crm::Ai::WebSearch::Brave < Crm::Ai::WebSearch::Provider
  URL = 'https://api.search.brave.com/res/v1/web/search'.freeze

  def search(query, limit:)
    data = get_json(URL, { q: query.to_s.first(400), count: limit }, 'X-Subscription-Token' => @api_key)
    Array(data.dig('web', 'results')).filter_map { |item| result(item['title'], item['url'], item['description']) }.first(limit)
  end

  private

  # A wrong key comes back as 422 (SUBSCRIPTION_TOKEN_INVALID); no plan as 404.
  def error_code(status, body)
    return 'invalid_key' if [404, 422].include?(status) && body.include?('SUBSCRIPTION_')

    super
  end
end
