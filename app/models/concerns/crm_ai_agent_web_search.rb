# Pode pesquisar na web, in the Configuração of a CrmAiAgent: 'account' follows
# Configurações da IA, 'on' or 'off' decide here (Crm::Ai::WebSearch::Session).
# No web_search_provider = the main one of the account.
module CrmAiAgentWebSearch
  extend ActiveSupport::Concern

  included do
    validates :web_search, inclusion: { in: Crm::Ai::WebSearch::AGENT_CHOICES, message: ->(*) { error_text(:web_search_invalid) } },
                           if: :web_search_column?
    validates :web_search_provider, inclusion: { in: Crm::Ai::WebSearch::PROVIDER_IDS, message: ->(*) { error_text(:web_search_provider_invalid) } },
                                    allow_nil: true, if: :web_search_column?

    before_validation :normalize_web_search, if: :web_search_column?
  end

  private

  # Older data migrations save this model before the column exists.
  def web_search_column?
    has_attribute?(:web_search)
  end

  def normalize_web_search
    self.web_search = web_search.to_s.strip.downcase.presence || 'account'
    self.web_search_provider = web_search_provider.to_s.strip.downcase.presence
  end
end
