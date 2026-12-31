# What the Curador, Auditor e Treinador (Crm::Ai::SelfLearning) suggests for
# the whole team, each as a pending CrmKnowledgeSuggestion:
#   - a short fact of the company (kind 'company_memory');
#   - a resposta rápida (kind 'canned_response'; title = the shortcut, content
#     = the text): a reply the team writes again and again to different
#     customers. A shortcut or a text the account already has, or one that
#     waits for review, is not suggested again.
# Only a person turns them into respostas rápidas; company facts too, unless the
# Curador saves alone (Crm::Ai::KnowledgeAutoSave).
module Crm::Ai::SelfLearningTeam
  MAX_FACTS = 1
  MAX_REPLIES = 1
  REPLY_CHARS = 500
  # The latest shortcuts (saved and waiting) listed in the prompt; the check looks at all of them.
  KNOWN_CODES = 100

  private

  # Whether the suggestion was saved. One that is not valid is lost alone: the
  # conversation was already read (and charged) and the reading goes on.
  def suggest(conversation, kind, **attributes)
    suggestion = CrmKnowledgeSuggestion.new(account: @account, kind: kind, source_conversation: conversation, **attributes)
    saved = suggestion.save
    @saved << suggestion if saved
    @run&.add_detail(saved ? kind : :errors)
    saved
  end

  # The company memory plus what waits for review.
  def known_facts
    @known_facts ||= CrmCompanyMemory.where(account_id: @account.id).oldest_first.pluck(:content) +
                     CrmKnowledgeSuggestion.where(account_id: @account.id).company_memories.pending.pluck(:content)
  end

  def store_facts(conversation, facts)
    facts.first(MAX_FACTS).count do |fact|
      next false if known_facts.size >= CrmCompanyMemory::MAX_PER_ACCOUNT || known_facts.any? { |known| known.casecmp?(fact) }

      known_facts << fact
      suggest(conversation, 'company_memory', content: fact)
    end
  end

  def known_codes
    @known_codes ||= CannedResponse.where(account_id: @account.id).order(id: :desc).limit(KNOWN_CODES).pluck(:short_code) +
                     CrmKnowledgeSuggestion.where(account_id: @account.id).canned_replies.pending.recent_first.limit(KNOWN_CODES).pluck(:title)
  end

  def store_replies(conversation, replies)
    replies.first(MAX_REPLIES).count do |reply|
      next false if reply_known?(reply)

      suggestion = CrmKnowledgeSuggestion.new(account: @account, kind: 'canned_response', source_conversation: conversation,
                                              title: reply[:code], content: reply[:content])
      next false unless suggestion.save

      known_codes << reply[:code]
      @run&.add_detail(:canned_response)
      true
    end
  end

  def reply_known?(reply)
    known_codes.any? { |code| code.to_s.casecmp?(reply[:code]) } ||
      CrmKnowledgeSuggestion.reply_code_taken?(@account, reply[:code]) ||
      CannedResponse.where(account_id: @account.id).exists?(content: reply[:content])
  end
end
