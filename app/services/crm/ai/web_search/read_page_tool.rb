# Reads the text of one public page (a search result or a link the customer sent),
# through a web search service that reads pages (Crm::Ai::WebSearch::Session).
class Crm::Ai::WebSearch::ReadPageTool < RubyLLM::Tool
  description 'Read the text of one public web page, from a web_search result or a link the customer sent. Cite the site and ' \
              'the link of what you use.'
  parameter :url, description: 'The full link of the page, starting with https:// or http://'

  def self.tool_name
    'read_web_page'
  end

  def initialize(session:)
    super()
    @session = session
  end

  def name
    self.class.tool_name
  end

  def execute(url: nil)
    @session.read(url)
  end
end
