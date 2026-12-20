# The web search as the model sees it (Crm::Ai::WebSearch::Session decides what runs).
class Crm::Ai::WebSearch::SearchTool < RubyLLM::Tool
  description 'Search the public web. Use it only for public information that is not in your instructions, the company memory ' \
              'or the knowledge base. Never put personal data of the customer in the query. Cite the site and the link of what you use.'
  parameter :query, description: 'What to search, in a few plain words (no names, phones, e-mails or documents)'

  def self.tool_name
    'web_search'
  end

  def initialize(session:)
    super()
    @session = session
  end

  def name
    self.class.tool_name
  end

  def execute(query: nil)
    @session.search(query)
  end
end
