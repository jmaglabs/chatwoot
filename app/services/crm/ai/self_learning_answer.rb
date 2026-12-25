# The answer of the AI to Crm::Ai::SelfLearning, cleaned: at most a title and a
# text per knowledge item, short facts of the company and notes about the
# contact. Anything with personal data (e-mail, CPF/CNPJ; phones in facts and
# notes) is dropped; an answer that is not JSON gives nothing.
#
#   Crm::Ai::SelfLearningAnswer.parse('{"items":[{"title":"Trocas","content":"Até 30 dias."}]}')
#   # => { items: [{ title: 'Trocas', content: 'Até 30 dias.' }], company: [], memories: [] }
module Crm::Ai::SelfLearningAnswer
  LEARNING = Crm::Ai::SelfLearning

  module_function

  def parse(content)
    json = content.to_s[/\{.*\}/m]
    data = json ? JSON.parse(json) : {}
    data = {} unless data.is_a?(Hash)
    { items: Array(data['items']).filter_map { |item| clean(item) },
      company: Array(data['company']).filter_map { |fact| clean_memory(fact) },
      memories: Array(data['memories']).filter_map { |memory| clean_memory(memory) } }
  rescue JSON::ParserError
    { items: [], company: [], memories: [] }
  end

  def clean_memory(memory)
    return unless memory.is_a?(Hash)

    text = memory['content'].to_s.squish.truncate(LEARNING::MEMORY_CHARS, omission: '')
    return if text.blank? || LEARNING::PERSONAL_DATA.match?(text) || LEARNING::PHONE.match?(text)

    text
  end

  def clean(item)
    return unless item.is_a?(Hash)

    title = item['title'].to_s.squish.truncate(LEARNING::TITLE_CHARS, omission: '')
    content = item['content'].to_s.strip.truncate(LEARNING::CONTENT_CHARS, omission: '')
    return if title.blank? || content.blank?
    return if LEARNING::PERSONAL_DATA.match?(title) || LEARNING::PERSONAL_DATA.match?(content)

    { title: title, content: content }
  end
end
