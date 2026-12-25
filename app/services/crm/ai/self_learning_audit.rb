# The part of Crm::Ai::SelfLearning shared with the audit (Curador e Auditor):
# a call made by the daily audit also learns (#wants?, #prompt_for, #absorb),
# and a reading that finds a conversation to rate also rates it (#call_options,
# #rate). Each conversation is read once for both parts.
module Crm::Ai::SelfLearningAudit
  # Whether the Curador still has to read this conversation: learning on and
  # reading by itself (not "Só quando eu pedir"), a reply written by a person,
  # changed since its last reading and room in the queue of suggestions. The
  # daily audit then learns in the same call.
  def wants?(conversation)
    settings.daily_learning? && !CrmKnowledgeSuggestion.queue_full?(@account) &&
      self.class.human_replies(@account).exists?(conversation_id: conversation.id) &&
      Crm::Ai::SelfLearningTargets.new(@account).include?(conversation.id)
  end

  # What to learn from this conversation, for a call made by the daily audit.
  def prompt_for(conversation)
    load_known_memories(conversation)
    prompt
  end

  # Keeps what a call made by the daily audit found (after #prompt_for): the
  # conversation counts as read and its suggestions wait for an administrator.
  def absorb(conversation, content, run: nil)
    @run = run
    remember(conversation)
    store(conversation, content)
  end

  private

  # Learning only, or learning and rating (the audit on and this conversation to rate).
  def call_options
    if @audit_target.nil?
      learning = Crm::Ai::SelfLearning
      return { system: prompt.text, temperature: learning::TEMPERATURE, max_tokens: learning::MAX_TOKENS }
    end

    both = Crm::Ai::CuratorAuditPrompt
    { system: both.new(learning: prompt, audit: audit.prompt).text(@audit_target.subject),
      temperature: both::TEMPERATURE, max_tokens: both::MAX_TOKENS }
  end

  def audit
    @audit ||= Crm::Ai::AuditPart.new(@account, now: @now)
  end

  # The rating of a call that also audited: the review and, for a mistake of an
  # AI agent, its instruction suggestion (counted with the suggestions).
  def rate(result)
    @audit_target ? audit.keep(@audit_target, result, run: @run) : 0
  end

  def prompt
    Crm::Ai::SelfLearningPrompt.new(titles: known_titles, facts: known_facts, memories: @known_memories, replies: known_codes,
                                    instructions: instructions)
  end

  # The Instruções personalizadas of the Curador e Auditor for learning.
  def instructions
    return @instructions if defined?(@instructions)

    @instructions = CrmAiTeamAgent.instructions_section(@account, CrmAiTeamAgent::CURATOR)
  end

  # A reading that also rates tells a person from an AI agent (an imported reply stays 'Agent').
  def speaker(message)
    return 'Customer' if message.incoming?
    return 'Agent' if @audit_target.nil?

    { 'User' => 'Human agent', 'AgentBot' => 'AI agent' }.fetch(message.sender_type, 'Agent')
  end
end
