# One reading of the Curador e Auditor (Equipe de IA) with both of its parts
# on: what to learn from a conversation (Crm::Ai::SelfLearningPrompt) and how
# to rate its service (Crm::Ai::AuditPrompt) in a single call. The answer is
# one flat JSON with the keys of both, so each part reads it with its own
# parser (Crm::Ai::SelfLearningAnswer.parse and Crm::Ai::AuditPrompt#parse):
#   {"items":[...],"company":[...],"replies":[...],
#    "scores":{...},"summary":"...","improvement":"...","excerpt":"...","rule":null}
#
#   Crm::Ai::CuratorAuditPrompt.new(learning: learning_prompt, audit: audit_prompt).text(subject)
class Crm::Ai::CuratorAuditPrompt
  # Enough for the longest suggestions and rating their limits allow (about 2 characters
  # a token in Portuguese). Only what is written is charged.
  MAX_TOKENS = 2_400
  TEMPERATURE = 0.1

  def initialize(learning:, audit:)
    @learning = learning
    @audit = audit
  end

  def text(subject)
    [
      'You read one customer service conversation of a company and do two jobs with it, in a single answer.',
      "# Job 1: knowledge\n\n#{@learning.rules.join("\n\n")}",
      "# Job 2: audit\n\n#{@audit.rules(subject).join("\n\n")}",
      "Answer only one JSON object with the keys of both jobs: #{answer_format}. #{@learning.answer_rules}",
      Crm::Ai::SelfLearningPrompt::DATA_RULE,
      *@learning.known_lists
    ].join("\n\n")
  end

  private

  # {"items":...,"replies":[...],"scores":...,"rule":null}: the two formats in one object.
  def answer_format
    "#{Crm::Ai::SelfLearningPrompt::ANSWER_FORMAT.delete_suffix('}')},#{Crm::Ai::AuditPrompt::ANSWER_FORMAT.delete_prefix('{')}"
  end
end
