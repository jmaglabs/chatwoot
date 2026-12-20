# Firecrawl: search (POST /v2/search) and page reading (POST /v2/scrape, the main
# content as markdown). https://docs.firecrawl.dev/api-reference/endpoint/search
class Crm::Ai::WebSearch::Firecrawl < Crm::Ai::WebSearch::Provider
  BASE_URL = 'https://api.firecrawl.dev/v2'.freeze

  def self.reads_pages?
    true
  end

  def search(query, limit:)
    data = post_json("#{BASE_URL}/search", { query: query, limit: limit }, bearer)
    items = data['data'].is_a?(Hash) ? data.dig('data', 'web') : data['data']
    Array(items).filter_map { |item| result(item['title'], item['url'], item['description']) }.first(limit)
  end

  def read(url)
    data = post_json("#{BASE_URL}/scrape", { url: url, formats: ['markdown'], onlyMainContent: true }, bearer)
    text = data.dig('data', 'markdown').to_s
    raise Error, 'no_page' if text.blank?

    metadata = data.dig('data', 'metadata') || {}
    Page.new(title: metadata['title'].to_s.squish.presence, url: metadata['sourceURL'].presence || url, text: text)
  end
end
