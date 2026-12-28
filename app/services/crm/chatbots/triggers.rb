# Chooses the chatbot that starts with a customer message, among the live ones
# of the inbox: first a keyword (the longest one found wins), then an answer to
# a story or a mention in one (Instagram), then the first contact, then any
# message. On a tie the oldest chatbot wins.
class Crm::Chatbots::Triggers
  # stories: the story triggers the messages set off (Crm::Chatbots.story_trigger).
  def initialize(conversation, texts, stories: [])
    @conversation = conversation
    @stories = stories
    @text = Crm::Followups::KeywordClassifier.normalize(texts.join("\n"))
  end

  def chatbot
    by_keyword || by_story || (with('first_contact') if first_contact?) || with('any_message')
  end

  def by_keyword
    return if @text.blank?

    found = chatbots.map { |chatbot| [chatbot, longest_keyword(chatbot)] }.max_by.with_index { |(_, length), index| [length, -index] }
    found&.last.to_i.positive? ? found.first : nil
  end

  private

  def by_story
    @stories.lazy.filter_map { |type| with(type) }.first
  end

  def chatbots
    @chatbots ||= CrmChatbot.live_in(@conversation.inbox).includes(:published_version).to_a
  end

  def triggers(chatbot)
    Crm::Chatbots::Flow.new(chatbot.published_version.flow).triggers
  end

  def with(type)
    chatbots.find { |chatbot| triggers(chatbot).any? { |trigger| trigger['type'] == type } }
  end

  def longest_keyword(chatbot)
    triggers(chatbot).select { |trigger| trigger['type'] == 'keyword' }.flat_map do |trigger|
      words = trigger['keywords'].map { |word| Crm::Followups::KeywordClassifier.normalize(word) }.compact_blank
      words.select { |word| matches?(trigger['match'], word) }.map(&:length)
    end.max.to_i
  end

  def matches?(match, word)
    case match
    when 'exact' then @text.gsub(/[[:punct:]]+\z/, '').strip == word.gsub(/[[:punct:]]+\z/, '').strip
    when 'starts_with' then @text.match?(/\A#{Regexp.escape(word)}(?![[:alnum:]])/)
    else Crm::Followups::KeywordClassifier.match?(@text, word)
    end
  end

  # The customer never wrote before, nobody wrote to them here and no chatbot ran here.
  def first_contact?
    return false if @conversation.messages.outgoing.exists?(private: false) || CrmChatbotRun.exists?(conversation_id: @conversation.id)

    others = Conversation.where(account_id: @conversation.account_id, contact_id: @conversation.contact_id).where.not(id: @conversation.id)
    !Message.incoming.exists?(conversation_id: others.select(:id))
  end
end
