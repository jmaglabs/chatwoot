# Tavily: search (POST /search) and page reading (POST /extract).
# https://docs.tavily.com/documentation/api-reference/endpoint/search
class Crm::Ai::WebSearch::Tavily < Crm::Ai::WebSearch::Provider
  BASE_URL = 'https://api.tavily.com'.freeze

  def self.reads_pages?
    true
  end

  def search(query, limit:)
    data = post_json("#{BASE_URL}/search", { query: query, max_results: limit, search_depth: 'basic' }, bearer)
    Array(data['results']).filter_map { |item| result(item['title'], item['url'], item['content']) }.first(limit)
  end

  def read(url)
    data = post_json("#{BASE_URL}/extract", { urls: [url], format: 'text' }, bearer)
    item = Array(data['results']).first
    raise Error, 'no_page' if item.nil? || item['raw_content'].blank?

    Page.new(title: item['title'].to_s.squish.presence, url: item['url'].presence || url, text: item['raw_content'].to_s)
  end
end
