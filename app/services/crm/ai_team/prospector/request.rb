# What a person asked the Prospector, read without an AI call:
#   Crm::AiTeam::Prospector::Request.parse('Ache 50 clínicas odontológicas em Niterói com site e telefone')
#   # => query "clínicas odontológicas em Niterói", count 50, need_site and need_phone true
class Crm::AiTeam::Prospector::Request
  DEFAULT_COUNT = 20
  MAX_COUNT = 50
  MAX_QUERY = 200
  VERBS = /\A\s*(?:por\s+favor,?\s*)?(?:me\s+)?(?:prospecte|prospectar|ache|achar|encontre|encontrar|busque|buscar|procure|procurar|
           liste|listar|traga|trazer|quero|preciso\s+de|gere|gerar)\b\s*/ix
  FIELD = '(?:sites?|telefones?|whats\s?app|celular(?:es)?|contato)'.freeze
  FIELDS = /,?\s*\b(?:com|que\s+tenham|tendo)\s+#{FIELD}(?:\s*(?:,|e)\s*#{FIELD})*\b/i

  attr_reader :query, :count, :need_site, :need_phone

  def self.parse(text)
    new(text.to_s.squish)
  end

  def initialize(text)
    number = text[/\b(\d{1,3})\b/, 1]
    @count = number.to_i.positive? ? [number.to_i, MAX_COUNT].min : DEFAULT_COUNT
    @need_site = text.match?(/\bsites?\b/i)
    @need_phone = text.match?(/telefone|whats\s?app|celular|\bfone\b/i)
    @query = query_of(text, number)
  end

  private

  def query_of(text, number)
    query = text.sub(VERBS, '')
    query = query.sub(/\b#{number}\b\s*/, '') if number
    query = query.gsub(FIELDS, ' ').gsub(/\b(?:novos?\s+)?leads?\b/i, ' ').squish
    query = query.sub(/\A(?:de|das|dos|empresas\s+de)\s+/i, '').squish
    query.sub(/[.?!]+\z/, '').strip.first(MAX_QUERY)
  end
end
