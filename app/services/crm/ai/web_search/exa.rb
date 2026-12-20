# Exa: search (POST /search, with short highlights) and page reading (POST /contents).
# https://docs.exa.ai/reference/search
class Crm::Ai::WebSearch::Exa < Crm::Ai::WebSearch::Provider
  BASE_URL = 'https://api.exa.ai'.freeze

  def self.reads_pages?
    true
  end

  def search(query, limit:)
    body = { query: query, numResults: limit, type: 'auto', contents: { highlights: { maxCharacters: 400 } } }
    data = post_json("#{BASE_URL}/search", body, key_header)
    Array(data['results']).filter_map do |item|
      result(item['title'], item['url'], Array(item['highlights']).join(' ').presence || item['text'])
    end.first(limit)
  end

  def read(url)
    data = post_json("#{BASE_URL}/contents", { urls: [url], text: true }, key_header)
    item = Array(data['results']).first
    raise Error, 'no_page' if item.nil? || item['text'].blank?

    Page.new(title: item['title'].to_s.squish.presence, url: item['url'].presence || url, text: item['text'].to_s)
  end

  private

  def key_header
    { 'x-api-key' => @api_key }
  end
end
