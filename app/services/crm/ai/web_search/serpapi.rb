# SerpAPI: Google results (GET /search.json). It does not read pages. The
# connection test reads the account (GET /account.json), which is free.
# https://serpapi.com/search-api
class Crm::Ai::WebSearch::Serpapi < Crm::Ai::WebSearch::Provider
  BASE_URL = 'https://serpapi.com'.freeze

  def search(query, limit:)
    data = get_json("#{BASE_URL}/search.json", { engine: 'google', q: query, api_key: @api_key })
    raise Error, 'unavailable' if data['error'].present? && data['organic_results'].blank?

    Array(data['organic_results']).filter_map { |item| result(item['title'], item['link'], item['snippet']) }.first(limit)
  end

  def test_connection
    get_json("#{BASE_URL}/account.json", { api_key: @api_key })
    nil
  rescue Error => e
    e.code
  end
end
