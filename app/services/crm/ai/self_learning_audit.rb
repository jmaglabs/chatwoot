# The part of Crm::Ai::SelfLearning shared with the audit (Curador e Auditor):
# a call made by the daily audit also learns (#wants?, #learning_prompt, #absorb),
# and a reading that finds a conversation to rate also rates it (#call_options,
# #rate). Each conversation is read once for both parts.
module Crm::Ai::SelfLearningAudit
  # Whether the Curador still has to read this conversation: learning on and
  # reading by itself (not "Só quando eu pedir"), a reply written by a person,
  # changed since its last reading. The daily audit then learns in the same call.
  def wants?(conversation)
    settings.daily_learning? &&
      self.class.human_replies(@account).exists?(conversation_id: conversation.id) &&
      Crm::Ai::SelfLearningTargets.new(@account).include?(conversation.id)
  end

  # What to learn from a conversation, for a call made by the daily audit.
  def learning_prompt
    prompt
  end

  # Keeps what a call made by the daily audit found (after #learning_prompt): the
  # conversation counts as read and its suggestions wait for an administrator.
  def absorb(conversation, content, run: nil)
    @run = run
    remember(conversation)
    store(conversation, content)
  end

  private

  # Learning only, or also rating (the audit on and this conversation to rate) and
  # finding what is left to do (Crm::Ai::PendingPart).
  def call_options
    if @audit_target.nil? && @pending.nil?
      learning = Crm::Ai::SelfLearning
      return { system: prompt.text, temperature: learning::TEMPERATURE, max_tokens: learning::MAX_TOKENS }
    end

    joint = Crm::Ai::CuratorAuditPrompt
    parts = joint.new(learning: prompt, audit: @audit_target && audit.prompt, pending: @pending&.analysis)
    { system: parts.text(@audit_target&.subject), temperature: joint::TEMPERATURE, max_tokens: max_tokens }
  end

  def max_tokens
    limit = @audit_target ? Crm::Ai::CuratorAuditPrompt::MAX_TOKENS : Crm::Ai::SelfLearning::MAX_TOKENS
    @pending ? limit + Crm::Ai::PendingPart::MAX_TOKENS : limit
  end

  def audit
    @audit ||= Crm::Ai::AuditPart.new(@account, now: @now)
  end

  # The rating of a call that also audited: the review and, for a mistake of an
  # AI agent, its instruction suggestion (counted with the suggestions).
  def rate(result)
    @audit_target ? audit.keep(@audit_target, result, run: @run, limit: max_tokens) : 0
  end

  def prompt
    Crm::Ai::SelfLearningPrompt.new(titles: known_titles, facts: known_facts, replies: known_codes, instructions: instructions,
                                    source_rule: @source_rule)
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
