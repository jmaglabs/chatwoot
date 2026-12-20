# Daily self-learning of the CRM AI for one account. Reads conversations that
# a person resolved since the last run and asks the AI for:
#   - company facts the agent taught the customer (prices, deadlines,
#     policies, how-tos) that the knowledge base does not have yet;
#   - short facts every answer needs (opening hours, address, how the company
#     speaks) that the company memory does not have yet;
#   - lasting notes about that contact (preferences, interests) that the
#     contact's memory does not have yet.
# Each one becomes a pending CrmKnowledgeSuggestion: only an administrator
# puts it in the knowledge base, in the company memory or in the contact's memory.
#
#   Crm::Ai::SelfLearning.new(account).perform # => suggestions created
#
# Off unless the account turned self-learning on. Calls go through
# Crm::Ai::Client (feature 'self_learning'), so the AI switch, budget and
# provider checks apply; a blocked call stops the run and the next one
# continues from the same conversation. Each conversation uses the provider of
# its AI agent, or "Funções sem agente": one without a key is skipped.
class Crm::Ai::SelfLearning
  FEATURE = 'self_learning'.freeze
  MAX_CONVERSATIONS = 10
  FIRST_LOOKBACK = 1.day
  HISTORY_LIMIT = 30
  MESSAGE_CHARS = 1_000
  MAX_ITEMS = 2
  MAX_MEMORIES = 2
  MAX_FACTS = 1
  MEMORY_CHARS = 300
  TITLE_CHARS = 100
  CONTENT_CHARS = 800
  KNOWN_TITLES = 150
  MAX_TOKENS = 800
  TEMPERATURE = 0.2
  # Personal data never becomes company knowledge: e-mail addresses and
  # Brazilian CPF/CNPJ numbers drop the item even if the model kept them.
  PERSONAL_DATA = %r{[^\s@]+@[^\s@]+\.[a-z]{2,}|\b\d{3}\.?\d{3}\.?\d{3}-?\d{2}\b|\b\d{2}\.?\d{3}\.?\d{3}/?\d{4}-?\d{2}\b}i
  # Contact notes also drop phone numbers (+international, or 8-9 digits with an
  # optional area code); amounts such as 1.500.000 and dates do not match.
  PHONE = /\+\d[\d\s().-]{7,}\d|(?<!\d)(?:\(?\d{2}\)?[\s.-]?)?9?\d{4}[\s.-]?\d{4}(?!\d)/

  def initialize(account, now: Time.current)
    @account = account
    @now = now
  end

  # run (CrmAiBackgroundRun, optional) gets the counts shown in Uso da IA >
  # Em segundo plano: conversations read and suggestions of each kind.
  def perform(run: nil)
    @run = run
    reason = skip_reason
    return 0.tap { @run&.skip!(reason) } if reason

    read, created, cursor = read_candidates
    settings.update!(self_learning_checked_until: next_cursor(cursor))
    @run&.assign_attributes(items_processed: read, items_created: created)
    created
  end

  private

  def settings
    @settings ||= CrmAiSetting.for(@account)
  end

  # [conversations read, suggestions created, where the next run starts].
  def read_candidates
    read = created = 0
    candidates.each do |conversation|
      result = next_result(conversation, read)
      return [read, created, conversation.updated_at - 1.second] if result.nil?

      read += 1
      created += store(conversation, result.content) if result.ok?
    end
    [read, created, @now]
  end

  # nil stops the run (a full queue or a blocked account); the next run
  # resumes from this conversation.
  def next_result(conversation, read)
    if CrmKnowledgeSuggestion.queue_full?(@account)
      @run&.skip!('queue_full') if read.zero?
      return
    end
    result = analyze(conversation)
    result unless result.account_blocked?
  end

  # Why the run cannot start (nil: it can): learning off, or the AI cannot be called.
  def skip_reason
    return 'off' unless settings.persisted? && settings.self_learning_enabled?

    Crm::Ai::Client.account_blocked_reason(@account)&.to_s
  end

  # Resolved conversations with at least one public reply written by a
  # person since the last run, oldest first, skipping the ones that already
  # gave a suggestion (instruction suggestions, from Crm::Ai::InstructionCoach,
  # do not count).
  def candidates
    since = settings.self_learning_checked_until || (@now - FIRST_LOOKBACK)
    @candidates ||= @account.conversations.resolved
                            .where(updated_at: since..@now)
                            .where(id: human_replies.select(:conversation_id))
                            .where.not(id: CrmKnowledgeSuggestion.where(account_id: @account.id).where.not(kind: 'instruction')
                                                                 .where.not(source_conversation_id: nil)
                                                                 .select(:source_conversation_id))
                            .reorder(:updated_at, :id).limit(MAX_CONVERSATIONS).to_a
  end

  # A full batch means there may be more: the next run starts after the last one.
  def next_cursor(cursor)
    return cursor if cursor < @now
    return candidates.last.updated_at if candidates.size >= MAX_CONVERSATIONS

    @now
  end

  def human_replies
    Message.where(account_id: @account.id, message_type: :outgoing, private: false, sender_type: 'User')
  end

  def analyze(conversation)
    messages = history(conversation)
    return Crm::Ai::Result.failure('empty_conversation', usage: nil) if messages.empty?

    load_known_memories(conversation)

    Crm::Ai::Client.new(account: @account, feature: FEATURE, conversation: conversation)
                   .chat(prompt: transcript(messages), system: prompt.text, temperature: TEMPERATURE, max_tokens: MAX_TOKENS)
  end

  def prompt
    Crm::Ai::SelfLearningPrompt.new(titles: known_titles, facts: known_facts, memories: @known_memories)
  end

  def history(conversation)
    conversation.messages.where(private: false, message_type: %i[incoming outgoing])
                .where.not(content: [nil, ''])
                .reorder(id: :desc).limit(HISTORY_LIMIT).to_a.reverse
  end

  def transcript(messages)
    lines = messages.map do |message|
      "#{message.incoming? ? 'Customer' : 'Agent'}: #{message.content.to_s.truncate(MESSAGE_CHARS)}"
    end
    "Finished conversation (oldest first):\n#{lines.join("\n")}"
  end

  def known_titles
    @known_titles ||= CrmKnowledgeItem.where(account_id: @account.id).recent_first.limit(KNOWN_TITLES).pluck(:title) +
                      CrmKnowledgeSuggestion.where(account_id: @account.id).knowledge.pending.recent_first.limit(KNOWN_TITLES).pluck(:title)
  end

  # The prompt lists only the latest titles; the check looks at all of them.
  def title_taken?(title)
    known_titles.any? { |known| known.casecmp?(title) } ||
      title_in?(CrmKnowledgeItem.where(account_id: @account.id), title) ||
      title_in?(CrmKnowledgeSuggestion.where(account_id: @account.id).knowledge.pending, title)
  end

  def title_in?(scope, title)
    scope.where(scope.arel_table[:title].lower.eq(title.downcase)).exists?
  end

  # The company memory plus what waits for review.
  def known_facts
    @known_facts ||= CrmCompanyMemory.where(account_id: @account.id).oldest_first.pluck(:content) +
                     CrmKnowledgeSuggestion.where(account_id: @account.id).company_memories.pending.pluck(:content)
  end

  # Notes of the conversation's contact plus its pending suggestions; nil
  # when there is no contact or the contact has no room for more notes.
  def load_known_memories(conversation)
    contact = conversation.contact
    return @known_memories = nil if contact.nil?

    saved = CrmContactMemory.where(account_id: @account.id, contact_id: contact.id).oldest_first.pluck(:content)
    pending = CrmKnowledgeSuggestion.where(account_id: @account.id, contact_id: contact.id).contact_memories.pending.pluck(:content)
    room = CrmContactMemory::MAX_PER_CONTACT - saved.size - pending.size
    @memory_room = [room, MAX_MEMORIES].min
    @known_memories = saved + pending
  end

  def store(conversation, content)
    data = parse(content)
    store_items(conversation, data[:items]) + store_facts(conversation, data[:company]) + store_memories(conversation, data[:memories])
  end

  def store_items(conversation, items)
    items.first(MAX_ITEMS).count do |item|
      next false if title_taken?(item[:title])

      known_titles << item[:title]
      @run&.add_detail(:knowledge)
      CrmKnowledgeSuggestion.create!(account: @account, source_conversation: conversation, **item)
    end
  end

  def store_facts(conversation, facts)
    facts.first(MAX_FACTS).count do |fact|
      next false if known_facts.size >= CrmCompanyMemory::MAX_PER_ACCOUNT || known_facts.any? { |known| known.casecmp?(fact) }

      known_facts << fact
      @run&.add_detail(:company_memory)
      CrmKnowledgeSuggestion.create!(account: @account, kind: 'company_memory', source_conversation: conversation, content: fact)
    end
  end

  def store_memories(conversation, memories)
    return 0 if @known_memories.nil? || @memory_room.to_i <= 0

    memories.first(@memory_room).count do |memory|
      next false if @known_memories.any? { |known| known.casecmp?(memory) }

      @known_memories << memory
      @run&.add_detail(:contact_memory)
      CrmKnowledgeSuggestion.create!(account: @account, kind: 'contact_memory', contact: conversation.contact,
                                     source_conversation: conversation, content: memory)
    end
  end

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

    text = memory['content'].to_s.squish.truncate(MEMORY_CHARS, omission: '')
    return if text.blank? || PERSONAL_DATA.match?(text) || PHONE.match?(text)

    text
  end

  def clean(item)
    return unless item.is_a?(Hash)

    title = item['title'].to_s.squish.truncate(TITLE_CHARS, omission: '')
    content = item['content'].to_s.strip.truncate(CONTENT_CHARS, omission: '')
    return if title.blank? || content.blank?
    return if PERSONAL_DATA.match?(title) || PERSONAL_DATA.match?(content)

    { title: title, content: content }
  end
end
