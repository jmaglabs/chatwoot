# Serper.dev: Google results (POST /search) and Google Maps places (POST
# /places), used by the Prospector of the Equipe de IA to find companies. It
# does not read pages. Each call spends credits of the account's Serper plan.
# https://serper.dev
class Crm::Ai::WebSearch::Serper < Crm::Ai::WebSearch::Provider
  BASE_URL = 'https://google.serper.dev'.freeze
  # Google answers in Portuguese, from Brazil: the accounts of this fork.
  REGION = { gl: 'br', hl: 'pt-br' }.freeze
  PLACES_PER_PAGE = 10

  # A company of Google Maps, with only what Google shows to anyone.
  Place = Data.define(:name, :phone, :website, :address, :category, :rating, :reviews, :cid)

  def search(query, limit:)
    data = post_json("#{BASE_URL}/search", REGION.merge(q: query.to_s.first(400), num: limit.clamp(1, 10)), headers)
    Array(data['organic']).filter_map { |item| result(item['title'], item['link'], item['snippet']) }.first(limit)
  end

  # One page of companies of Google Maps for the words (e.g. "clínicas odontológicas em Niterói").
  def places(query, page: 1)
    data = post_json("#{BASE_URL}/places", REGION.merge(q: query.to_s.first(400), page: page), headers)
    Array(data['places']).filter_map { |item| place(item) }
  end

  private

  def headers
    { 'X-API-KEY' => @api_key }
  end

  def place(item)
    name = clean(item['title'], 120)
    return if name.blank?

    Place.new(name: name, phone: clean(item['phoneNumber'], 40), website: web_address(item['website']),
              address: clean(item['address'], 200), category: clean(item['category'], 80), rating: item['rating'],
              reviews: item['ratingCount'], cid: item['cid'].to_s.first(40).presence)
  end

  def clean(text, size)
    text.to_s.squish.first(size).presence
  end

  def web_address(url)
    url = url.to_s.strip
    url.match?(%r{\Ahttps?://}i) ? url.first(300) : nil
  end

  # Serper answers a plan without credits with 400 "Not enough credits".
  def error_code(status, body)
    return 'no_credits' if status == 400 && body.match?(/credit/i)

    super
  end
end
