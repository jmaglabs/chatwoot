# The AI keeps its own memory of each contact: after each new message, of the customer, of a person of the team
# or of the AI, it reads what is new in that conversation and adds, corrects or removes its notes
# (CrmContactMemory, source 'ai'), which every conversation of the contact then has (Crm::Ai::Context).
#
#   Crm::Ai::ContactMemoryReading.message_created!(message) # asks for a reading WAIT later
#   Crm::Ai::ContactMemoryReading.new(conversation, message_id: id).perform
#
# - Messages in a row are read together: only the newest one is read, with all that is new before it, unless
#   something waits for longer than MAX_WAIT.
# - Each message is read once (CrmContactMemoryRead), also when the answer of the AI is of no use, as it was paid.
#   Only what is new of the last LOOKBACK: turning it on never reads the history of the account.
# - Only when who writes is proven (Crm::Ai::PersonProof): what a stranger types never becomes a note of somebody else.
#   Not for a group, a contact the AI does not answer, in the blacklist or anonymized.
# - Private notes of the team are never read.
# - It uses the cheapest AI of the account, without reserves: this work is worth little per call and is done often.
#   At most DAILY_LIMIT readings an account in 24 hours.
class Crm::Ai::ContactMemoryReading
  FEATURE = 'contact_memory'.freeze
  WAIT = 15.seconds
  MAX_WAIT = 2.minutes
  LOOKBACK = 24.hours
  # An older message was imported from another system.
  JUST_SENT = 1.hour
  DAILY_LIMIT = 1_000
  MAX_NEW = 20
  MAX_BEFORE = 6
  # How long an audio may take to become text (an agent transcribes it to answer).
  AUDIO_WAIT = 1.minute
  # Longer than any answer of the AI; only counts when the process dies half way.
  READING_LOCK = 3.minutes
  BUSY_WAIT = 15.seconds
  SLOW_DOWN = 1.minute
  TEMPERATURE = 0.1
  # The JSON of a few notes, with room for a model that thinks before it answers. Only what is written is charged.
  MAX_TOKENS = 1_200
  # The size of a common reading, to choose the cheapest AI.
  USUAL_TOKENS = { input_tokens: 1_500, output_tokens: 150 }.freeze
  # Failures of the text itself: the same messages would fail again.
  FAILS_AGAIN = %w[content_filtered context_too_long bad_request empty_reply].freeze

  class << self
    def message_created!(message)
      return unless worth_reading?(message) && enabled?(message.account)

      Crm::Ai::ContactMemoryJob.set(wait: WAIT).perform_later(message.conversation_id, message.id)
    end

    def enabled?(account)
      settings = CrmAiSetting.for(account)
      settings.enabled? && settings.contact_memory_enabled? && settings.ai_chain.any? && AccountModules.enabled?(account, :ai_agents)
    end

    # The AI that reads, or nil: the one of the list that costs less for a reading.
    def provider_for(account, settings: nil)
      Crm::Ai::AccountChain.new(account, settings: settings).cheapest(**USUAL_TOKENS)
    end

    # Also a photo or a sticker, which has nothing to read: it may be the newest one of messages in a row.
    def worth_reading?(message)
      (message.incoming? || message.outgoing?) && !message.private? && message.created_at > JUST_SENT.ago && !message.conversation.group_chat? &&
        !automatic?(message)
    end

    private

    # A campaign goes to many contacts at once: it is read with the answer of each one, if there is one.
    def automatic?(message)
      message.additional_attributes.to_h['campaign_id'].present? || message.auto_reply_email?
    end
  end

  def initialize(conversation, message_id:)
    @conversation = conversation
    @account = conversation.account
    @message_id = message_id
  end

  # nil, or how long to wait to try again.
  def perform
    return unless turn? && allowed?
    return BUSY_WAIT if audio_on_its_way?

    wait = BUSY_WAIT
    key = format(Redis::Alfred::CRM_CONTACT_MEMORY_MUTEX, contact_id: @conversation.contact_id)
    Redis::LockManager.new.with_lock(key, READING_LOCK) { wait = read }
    wait
  end

  private

  # A newer message asked for a reading of its own, which will have this one too. An automatic one asks for none.
  def turn?
    waiting = unread.reorder(:id).pick(:created_at)
    return false if waiting.nil?

    waiting < MAX_WAIT.ago || unread.where(id: (@message_id + 1)..).none? { |message| self.class.worth_reading?(message) }
  end

  def allowed?
    self.class.enabled?(@account) && person_known? && public_messages.incoming.exists? && Crm::AiTeam.blocked_reason(@account).nil? &&
      within_limit?
  end

  def person_known?
    contact = @conversation.contact
    return false unless Crm::Ai::PersonProof.proven?(@conversation)

    !Crm::AiAgents.contact_ai_blocked?(@conversation) && !ContactBlacklist.blocked?(contact) && !anonymized?(contact)
  end

  def anonymized?(contact)
    contact.additional_attributes.to_h.key?('lgpd_anonymized_at')
  end

  def within_limit?
    CrmAiUsage.where(account_id: @account.id, feature: FEATURE, created_at: 24.hours.ago..).count < DAILY_LIMIT
  end

  def audio_on_its_way?
    unread.where(created_at: AUDIO_WAIT.ago..).includes(:attachments).any? do |message|
      message.attachments.any? { |attachment| attachment.audio? && Crm::Ai::ContactMemoryPrompt.transcript(attachment).nil? }
    end
  end

  # Under the lock of the contact: another reading may have just read these messages.
  def read
    messages = new_messages
    return if messages.empty?

    contact_id = @conversation.contact_id
    prompt = Crm::Ai::ContactMemoryPrompt.new(@conversation, messages: messages, before: messages_before(messages.first))
    return mark(messages) if prompt.nothing_new?

    result = ask(prompt)
    return if result.nil? || result.blocked?
    return failed(result, messages) unless result.ok?

    mark(messages)
    save(prompt.changes(result.content), contact_id)
    nil
  end

  # What was read stays unread, for the next message, unless it would fail again.
  def failed(result, messages)
    mark(messages) if FAILS_AGAIN.include?(result.error_code)
    SLOW_DOWN if result.error_code == 'rate_limited'
  end

  # The contact may have been joined to another one or anonymized while the AI was reading. Neither can happen while
  # the notes are saved: both change the contact, which is locked.
  def save(changes, contact_id)
    return if changes.empty?

    Contact.transaction do
      next unless Contact.lock('FOR NO KEY UPDATE').exists?(id: contact_id)

      @conversation = Conversation.find(@conversation.id)
      Crm::Ai::ContactMemoryChanges.new(@conversation, changes).apply! if @conversation.contact_id == contact_id && person_known?
    end
  end

  def ask(prompt)
    provider = self.class.provider_for(@account)
    return if provider.nil? || provider.resting?

    Crm::Ai::Client.new(account: @account, feature: FEATURE, source: @conversation, conversation: @conversation, provider: provider,
                        reserves: false)
                   .chat(prompt: prompt.text, system: prompt.system, temperature: TEMPERATURE, max_tokens: MAX_TOKENS)
  end

  def mark(messages)
    CrmContactMemoryRead.mark!(@conversation, messages.last.id)
    nil
  end

  # The newest ones, when there are more than fit.
  def new_messages
    unread.reorder(id: :desc).limit(MAX_NEW).includes(:attachments).to_a.reverse
  end

  def messages_before(message)
    public_messages.where(id: ...message.id).reorder(id: :desc).limit(MAX_BEFORE).includes(:attachments).to_a.reverse
  end

  def unread
    public_messages.where(id: (CrmContactMemoryRead.last_id(@conversation) + 1).., created_at: LOOKBACK.ago..)
  end

  def public_messages
    @conversation.messages.where(private: false, message_type: %i[incoming outgoing])
  end
end
