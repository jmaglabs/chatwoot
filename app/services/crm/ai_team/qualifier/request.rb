# What a person asked the Qualificador (SDR), read without an AI call:
#   Crm::AiTeam::Qualifier::Request.parse('Qualifique os leads da última busca')
#   # => mode :qualify, count 10, last_search true
#   Crm::AiTeam::Qualifier::Request.parse('Prepare o primeiro contato com 15 leads quentes')
#   # => mode :first_contact, count 15, temperatures ["hot"]
class Crm::AiTeam::Qualifier::Request
  DEFAULT_COUNT = 10
  MAX_COUNT = 20
  # First contact: at most what the daily limit allows (Crm::AiTeam::Qualifier::FirstContact::MAX_DAILY).
  DEFAULT_CONTACTS = 20
  MAX_CONTACTS = 50
  FIRST_CONTACT = /primeiro\s+contato|first\s+contact|abordag|approach|
                   (?:enviar|envie|mandar|mande|send)\s+(?:o\s+|um\s+|the\s+|a\s+)?(?:modelo|template)/ix
  TEMPERATURES = { 'hot' => /quentes?|\bhot\b/i, 'warm' => /mornos?|mornas?|\bwarm\b/i, 'cold' => /\bfri[oa]s?\b|\bcold\b/i }.freeze

  attr_reader :mode, :count, :last_search, :again, :temperatures

  def self.parse(text)
    new(text.to_s.squish)
  end

  def initialize(text)
    @mode = text.match?(FIRST_CONTACT) ? :first_contact : :qualify
    @count = count_of(text)
    @last_search = text.match?(/[uú]ltima (?:busca|pesquisa|prospec)|last search/i)
    @again = text.match?(/de novo|novamente|outra vez|requalifi|again/i)
    @temperatures = TEMPERATURES.select { |_temperature, pattern| text.match?(pattern) }.keys
  end

  def first_contact?
    mode == :first_contact
  end

  private

  def count_of(text)
    number = text[/\b(\d{1,3})\b/, 1].to_i
    default, max = first_contact? ? [DEFAULT_CONTACTS, MAX_CONTACTS] : [DEFAULT_COUNT, MAX_COUNT]
    number.positive? ? [number, max].min : default
  end
end
