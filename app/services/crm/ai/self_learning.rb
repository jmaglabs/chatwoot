# Self-learning of the CRM AI for one account, the work of the Curador de
# conhecimento (Equipe de IA). Reads conversations a person answered and asks the AI for:
#   - company facts the agent taught the customer (prices, deadlines,
#     policies, how-tos) that the knowledge base does not have yet;
#   - short facts every answer needs (opening hours, address, how the company
#     speaks) that the company memory does not have yet;
#   - a reply the team writes again and again, for a resposta rápida
#     (Crm::Ai::SelfLearningTeam).
# Each one becomes a pending CrmKnowledgeSuggestion: an administrator puts it in
# the knowledge base, in the company memory or in the respostas rápidas; with the
# Curador on "Salvar sozinho", knowledge and facts that change nothing of what is
# there go in by themselves (Crm::Ai::KnowledgeAutoSave).
# It never writes about the contact: the contact's memory is only what a person types.
#
#   Crm::Ai::SelfLearning.new(account).perform # => suggestions created (daily run)
#   Crm::Ai::SelfLearning.new(account, now: run_start).perform(run: run, batch: 10) # one batch
#   Crm::Ai::SelfLearning.new(account).learn(conversation) # => one conversation, on demand
#
# With "A cada conversa resolvida", each one is read when it is resolved instead
# (Crm::Ai::ResolveLearning).
# The daily run is off unless the Curador is on and on "Uma vez por dia"; it reads every
# conversation with activity since the last run ("Todas as conversas do dia"), or up to
# the daily limit the administrator chose. With batch:, it reads that many and says
# whether more are left (more?): Crm::Ai::DailyReadingJob goes on from there.
# Calls go through Crm::Ai::Client (feature 'self_learning'), so the AI switch, budget and
# provider checks apply; a blocked call, or many in a row without an answer
# (Crm::Ai::FailureStreak), stops the run and the next one continues from the same conversation.
# It reads with the main AI of the account and its reserves, whoever answers in the
# conversation (Crm::AiTeam.client).
# A conversation read is remembered (CrmAiLearningRead) and not read again until it changes.
# Imported conversations (InboxHistoryImport) count: their replies may have no sender.
#
# Curador e Auditor: with the audit on too (Crm::Ai::AuditPart), a conversation
# the audit would rate is rated in the same call (Crm::Ai::CuratorAuditPrompt),
# and the daily audit, reading first, also learns here (Crm::Ai::SelfLearningAudit):
# each conversation is read once for both parts. A reading of a period may also find what
# is left to do in it, in the same call (Crm::Ai::PendingPart).
class Crm::Ai::SelfLearning
  include Crm::Ai::SelfLearningAudit
  include Crm::Ai::SelfLearningBatch
  include Crm::Ai::SelfLearningResolve
  include Crm::Ai::SelfLearningTeam

  FEATURE = 'self_learning'.freeze
  FIRST_LOOKBACK = 1.day
  HISTORY_LIMIT = 30
  MESSAGE_CHARS = 1_000
  MAX_ITEMS = 2
  FACT_CHARS = 300
  TITLE_CHARS = 100
  CONTENT_CHARS = 800
  KNOWN_TITLES = 150
  MAX_TOKENS = 950
  TEMPERATURE = 0.2
  # Personal data never becomes company knowledge: e-mail addresses and
  # Brazilian CPF/CNPJ numbers drop the item even if the model kept them.
  PERSONAL_DATA = %r{[^\s@]+@[^\s@]+\.[a-z]{2,}|\b\d{3}\.?\d{3}\.?\d{3}-?\d{2}\b|\b\d{2}\.?\d{3}\.?\d{3}/?\d{4}-?\d{2}\b}i
  # Company facts and replies also drop phone numbers (+international, or 8-9 digits with an
  # optional area code); amounts such as 1.500.000 and dates do not match.
  PHONE = /\+\d[\d\s().-]{7,}\d|(?<!\d)(?:\(?\d{2}\)?[\s.-]?)?9?\d{4}[\s.-]?\d{4}(?!\d)/

  # rates: false only learns, even with the audit on.
  def initialize(account, now: Time.current, rates: true)
    @account = account
    @now = now
    @rates = rates
    @more = false
  end

  # Outcome of learn: :ok (read), :skipped (not read, try the next one) or :stop
  # (the account cannot call the AI now: blocked, or its provider refused the key).
  Outcome = Struct.new(:status, :created, :reason)

  # Replies written by a person: by a user, or imported from another system without a sender.
  # The daily reading leaves the imported ones out (imported: false): a whole imported
  # history would take every daily slot and spend on old talks no one asked to read.
  # They are read only when an administrator asks the Curador for a reading.
  def self.human_replies(account, imported: true)
    replies = Message.where(account_id: account.id, message_type: :outgoing, private: false)
    return replies.where(sender_type: 'User') unless imported

    replies.where("messages.sender_type = 'User' OR (messages.sender_type IS NULL AND " \
                  "messages.additional_attributes -> 'import' IS NOT NULL)")
  end

  # run (CrmAiBackgroundRun, optional) gets the counts shown in Uso da IA >
  # Em segundo plano: conversations read and suggestions of each kind, added
  # batch after batch. The limit counts what the run already read.
  def perform(run: nil, batch: nil)
    @run = run
    @batch = batch
    reason = skip_reason
    return 0.tap { @run&.stop!(reason) } if reason

    read, created, cursor = read_candidates
    settings.update!(self_learning_checked_until: next_cursor(cursor))
    @run&.assign_attributes(items_processed: @run.items_processed + read, items_created: @run.items_created + created)
    @run&.stop!(@stopped) if @stopped
    created
  end

  # Reads one conversation now (a request to the Curador), whatever the schedule.
  def learn(conversation, run: nil)
    @run = run
    @asked = true
    result = analyze(conversation)
    return Outcome.new(:stop, 0, result.problem) if result.stops_reading?
    return Outcome.new(:skipped, 0, result.problem) unless read?(result)

    remember(conversation)
    @pending&.keep(result)
    Outcome.new(:ok, suggestions_of(conversation, result), nil)
  end

  private

  def settings
    @settings ||= CrmAiSetting.for(@account)
  end

  # [conversations read, suggestions created, where the next run starts].
  def read_candidates
    read = created = 0
    return nothing_left if take&.zero?

    candidates.each do |conversation|
      result = analyze(conversation)
      return [read, created, resume_at(conversation.updated_at - 1.second)] if stops?(result, conversation)

      next unless read?(result)

      read += 1
      remember(conversation)
      created += suggestions_of(conversation, result)
    end
    [read, created, @now]
  end

  # Saves what the answer brought: the suggestions created (0 when there was nothing to read).
  def suggestions_of(conversation, result)
    result.ok? ? store(conversation, result.content) + rate(result) : 0
  end

  # The limit was used up before (rating, with the audit on): the next run starts from the same point,
  # or from the last ones without an answer.
  def nothing_left
    @stopped = 'daily_limit' if candidate_scope.exists?
    [0, 0, resume_at(since)]
  end

  # A blocked account, a refused key or many conversations in a row without an answer: the next
  # run resumes from the first one not read. A conversation that failed is counted apart.
  def stops?(result, conversation)
    @stopped = result.problem if result.stops_reading?
    return true if @stopped

    failed = !read?(result)
    @run&.add_detail(:failed) if failed
    @stopped = Crm::Ai::FailureStreak::REASON if streak.add(failed ? result.problem : nil, at: conversation.updated_at)
    @stopped.present?
  end

  def streak
    @streak ||= Crm::Ai::FailureStreak.new(@run)
  end

  # Why the daily run cannot start (nil: it can): learning off or only on demand, or the AI
  # cannot be called.
  def skip_reason
    return 'off' unless settings.persisted? && settings.daily_learning?

    Crm::AiTeam.blocked_reason(@account)&.to_s
  end

  def since
    @since ||= settings.self_learning_checked_until || (@now - FIRST_LOOKBACK)
  end

  # Conversations (open or resolved) with at least one public reply written
  # by a person, changed since the last run, oldest first, skipping the ones
  # that already gave a suggestion (instruction suggestions, from
  # Crm::Ai::InstructionCoach, do not count) and the ones read since their
  # last activity: a run cut short goes on from where it was. The ones the audit
  # will rate when they are finished are read then, once for both parts.
  def candidates
    @candidates ||= (take ? candidate_scope.limit(take) : candidate_scope).to_a
  end

  def candidate_scope
    not_tried(@account.conversations.where(group_chat: false).where(updated_at: since..@now))
      .where(id: self.class.human_replies(@account, imported: false).select(:conversation_id))
      .where.not(id: suggested_conversation_ids)
      .where.not(id: CrmAiLearningRead.unchanged_conversation_ids(@account))
      .where.not(id: audit.waiting_conversation_ids)
      .reorder(:updated_at, :id)
  end

  def suggested_conversation_ids
    CrmKnowledgeSuggestion.where(account_id: @account.id).where.not(kind: 'instruction').where.not(source_conversation_id: nil)
                          .select(:source_conversation_id)
  end

  # Read, with an answer or with nothing to read: not read again until it changes.
  def read?(result)
    result.ok? || result.error_code == 'empty_conversation'
  end

  def remember(conversation)
    @remembered = @remembered.to_i + 1
    CrmAiLearningRead.mark!(conversation, last_message_id: conversation.messages.maximum(:id))
  end

  def analyze(conversation)
    @audit_target = @pending = nil
    messages = history(conversation)
    return Crm::Ai::Result.failure('empty_conversation', usage: nil) if messages.empty?

    @conversation_resolved = conversation.resolved?
    @audit_target = audit.for(conversation, run: @run) if @rates
    @pending = Crm::Ai::PendingPart.for(@run, conversation)

    Crm::AiTeam.client(@account, feature: FEATURE, conversation: conversation)
               .chat(prompt: @pending ? @pending.transcript : transcript(messages), **call_options)
  end

  def history(conversation)
    conversation.messages.where(private: false, message_type: %i[incoming outgoing])
                .where.not(content: [nil, ''])
                .reorder(id: :desc).limit(HISTORY_LIMIT).to_a.reverse
  end

  def transcript(messages)
    lines = messages.map do |message|
      "#{Crm::Ai::SelfLearningPrompt.speaker(message)}: #{message.content.to_s.truncate(MESSAGE_CHARS)}"
    end
    "#{transcript_title}:\n#{lines.join("\n")}"
  end

  def transcript_title
    @conversation_resolved ? 'Finished conversation (oldest first)' : 'Conversation (oldest first)'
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

  # Returns how many suggestions were left (see Crm::Ai::KnowledgeAutoSave, which
  # never runs for a reading a person asked for).
  def store(conversation, content)
    @saved = []
    data = Crm::Ai::SelfLearningAnswer.parse(content)
    created = store_items(conversation, data[:items]) + store_facts(conversation, data[:company]) +
              store_replies(conversation, data[:replies])
    return created if @asked

    created - Crm::Ai::KnowledgeAutoSave.new(@account, conversation: conversation, run: @run).perform(@saved)
  end

  def store_items(conversation, items)
    items.first(MAX_ITEMS).count do |item|
      next false if title_taken?(item[:title])

      known_titles << item[:title]
      suggest(conversation, 'knowledge', **item)
    end
  end
end
