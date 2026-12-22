# Web search of the AI agents (Configurações da IA > Pesquisa na web).
#
# Each account brings its own key of one or more search services (CrmAiWebSearchKey).
# An agent searches only when the account allows it (CrmAiSetting#web_search_allowed),
# the agent says yes, or follows the account default (CrmAiAgent#web_search), and one
# service with a key is turned on. Then it gets the tools web_search and, when a
# service reads pages, read_web_page (Crm::Ai::WebSearch::Session).
#
# A new service: one class in web_search/ with #search (and #read when it reads
# pages), one line in PROVIDERS and its name on the screen (settings/crmAi/helpers.js).
module Crm::Ai::WebSearch
  # Order of the cards on the screen.
  PROVIDERS = {
    'tavily' => 'Crm::Ai::WebSearch::Tavily',
    'firecrawl' => 'Crm::Ai::WebSearch::Firecrawl',
    'brave' => 'Crm::Ai::WebSearch::Brave',
    'exa' => 'Crm::Ai::WebSearch::Exa',
    'serpapi' => 'Crm::Ai::WebSearch::Serpapi',
    'serper' => 'Crm::Ai::WebSearch::Serper'
  }.freeze
  PROVIDER_IDS = PROVIDERS.keys.freeze
  # What an agent says: follow the account default, yes or no.
  AGENT_CHOICES = %w[account on off].freeze
  FEATURE = 'web_search'.freeze
  MAX_PER_CONVERSATION = 50
  SUMMARY_LENGTH = 60

  def self.provider_class(id)
    PROVIDERS[id.to_s]&.constantize
  end

  def self.reads_pages?(id)
    provider_class(id)&.reads_pages? || false
  end

  # What "Custos e execuções" shows of a search: short, without e-mails, phone
  # numbers, documents or other long numbers the model may have copied from the
  # conversation.
  def self.summary(query)
    text = query.to_s.squish
    text = text.gsub(/[^\s@]+@[^\s@]+/, '[e-mail]')
    text = text.gsub(%r{(?:\+?\d[\d\s()./-]{2,}\d)}) { |digits| digits.count('0-9') >= 4 ? '[número]' : digits }
    text.length > SUMMARY_LENGTH ? "#{text.first(SUMMARY_LENGTH - 1)}…" : text
  end

  # Only the site of a page, never its path or query (they may carry an id).
  def self.site_of(url)
    URI.parse(url.to_s.strip).host.to_s.downcase.delete_prefix('www.').presence
  rescue URI::InvalidURIError
    nil
  end
end
