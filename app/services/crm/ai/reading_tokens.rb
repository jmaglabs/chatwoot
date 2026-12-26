# The tokens one reading of the Curador e Auditor would use, for its estimate
# (Crm::Ai::SelfLearningEstimate): the real instructions of the account (with what it already
# knows and its criteria), the text of its conversations (Crm::Ai::ReadingSample) and the
# usual length of the answers. Measured on a reading of 2,300 conversations (26/12/2026).
#
# The titles already suggested go into every call, and the reading itself adds
# more, up to Crm::Ai::SelfLearning::KNOWN_TITLES: count is how many it would read.
#
#   Crm::Ai::ReadingTokens.new(account, sample, learns: true, rates: true, count: 1_000, provider: 'openai').average # => [input, output]
class Crm::Ai::ReadingTokens
  # Characters per token: of our instructions, in English, and of the texts in Portuguese.
  INSTRUCTIONS_CHARS = 4.0
  TEXT_CHARS = { 'anthropic' => 2.0 }.freeze
  OTHER_TEXT_CHARS = 3.0
  # Who speaks, in each line.
  MESSAGE_TOKENS = 2
  # The answer: suggestions, with and without the customer's words, and the rating.
  LEARNING_OUTPUT = { true => 165, false => 30 }.freeze
  RATING_OUTPUT = 280
  # Knowledge suggested per conversation with the customer's words, and a title in the list.
  TITLES_PER_CONVERSATION = 0.15
  TITLE_CHARS = 71

  # provider: of the AI that reads (each one counts the same text in its own way).
  def initialize(account, sample, learns:, rates:, count: 0, provider: nil) # rubocop:disable Metrics/ParameterLists
    @account = account
    @sample = sample
    @learns = learns
    @rates = rates
    @count = count
    @provider = provider
  end

  # [input, output] of a conversation, on average.
  def average
    share = @sample.rated_share
    with = of(true)
    without = of(false)
    [0, 1].map { |index| (with[index] * share) + (without[index] * (1 - share)) }
  end

  private

  def of(customer)
    text = @sample.average(customer)
    rates = @rates && customer
    input = text_tokens(text[:chars]) + (text[:messages] * MESSAGE_TOKENS)
    input += learning_tokens if @learns
    input += rating_tokens if rates
    [input, (@learns ? LEARNING_OUTPUT[customer] : 0) + (rates ? RATING_OUTPUT : 0)]
  end

  def text_tokens(chars)
    chars / TEXT_CHARS.fetch(@provider.to_s, OTHER_TEXT_CHARS)
  end

  def learning_tokens
    @learning_tokens ||= prompt_tokens(Crm::Ai::SelfLearning.new(@account).learning_prompt.text,
                                       Crm::Ai::SelfLearningPrompt.new(titles: [], facts: []).text) + text_tokens(new_titles * TITLE_CHARS)
  end

  def rating_tokens
    @rating_tokens ||= begin
      subject = Crm::Ai::AuditSubjects::Subject.new(handled_by: 'human')
      prompt_tokens(Crm::Ai::AuditPart.new(@account).prompt.system(subject), Crm::Ai::AuditPrompt.new([]).system(subject))
    end
  end

  # Ours, and what the account wrote or already knows.
  def prompt_tokens(text, ours)
    (ours.length / INSTRUCTIONS_CHARS) + text_tokens(text.length - ours.length)
  end

  # Titles the reading adds to the list, on average over its calls.
  def new_titles
    room = [Crm::Ai::SelfLearning::KNOWN_TITLES - CrmKnowledgeSuggestion.where(account_id: @account.id).knowledge.pending.count, 0].max
    added = @count * @sample.rated_share * TITLES_PER_CONVERSATION
    return 0 if room.zero? || added.zero?
    return added / 2 if added <= room

    room * (1 - (room / (2 * added)))
  end
end
