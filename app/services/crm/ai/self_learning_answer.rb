# The answer of the AI to Crm::Ai::SelfLearning, cleaned: at most a title and a
# text per knowledge item, short facts of the company, notes about the
# contact and respostas rápidas (a shortcut of letters, digits, - and _, and
# the text). Anything with personal data (e-mail, CPF/CNPJ; phones in facts,
# notes and replies) is dropped; an answer that is not JSON gives nothing.
#
#   Crm::Ai::SelfLearningAnswer.parse('{"items":[{"title":"Trocas","content":"Até 30 dias."}]}')
#   # => { items: [{ title: 'Trocas', content: 'Até 30 dias.' }], company: [], memories: [], replies: [] }
module Crm::Ai::SelfLearningAnswer
  LEARNING = Crm::Ai::SelfLearning

  module_function

  def parse(content)
    json = content.to_s[/\{.*\}/m]
    data = json ? JSON.parse(json) : {}
    data = {} unless data.is_a?(Hash)
    { items: list(data, 'items') { |item| clean(item) },
      company: list(data, 'company') { |fact| clean_memory(fact) },
      memories: list(data, 'memories') { |memory| clean_memory(memory) },
      replies: list(data, 'replies') { |reply| clean_reply(reply) } }
  rescue JSON::ParserError
    { items: [], company: [], memories: [], replies: [] }
  end

  def list(data, key, &)
    Array(data[key]).filter_map(&)
  end

  # "/Horário de Funcionamento" => "horario_de_funcionamento".
  def clean_reply(reply)
    return unless reply.is_a?(Hash)

    code = reply_code(reply['code'])
    content = reply['content'].to_s.strip.truncate(LEARNING::REPLY_CHARS, omission: '')
    return if code.length < 2 || content.blank?
    return if LEARNING::PERSONAL_DATA.match?(content) || LEARNING::PHONE.match?(content)

    { code: code, content: content }
  end

  def reply_code(text)
    code = I18n.transliterate(text.to_s).downcase.gsub(/[^a-z0-9_-]+/, '_').gsub(/\A[_-]+|[_-]+\z/, '')
    code.first(CrmKnowledgeSuggestion::MAX_REPLY_CODE)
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
