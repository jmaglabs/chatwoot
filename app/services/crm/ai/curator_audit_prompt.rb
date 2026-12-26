# One reading of the Curador e Auditor (Equipe de IA) with more than one of its
# parts: what to learn from a conversation (Crm::Ai::SelfLearningPrompt), how
# to rate its service (Crm::Ai::AuditPrompt) and what is left to do in it
# (Crm::Ai::PendingAnalysis) in a single call. The answer is one flat JSON with the
# keys of all, so each part reads it with its own parser
# (Crm::Ai::SelfLearningAnswer.parse, Crm::Ai::AuditPrompt#parse and Crm::Ai::PendingAnalysis#parse):
#   {"items":[...],"company":[...],"replies":[...],
#    "scores":{...},"summary":"...","improvement":"...","excerpt":"...","rule":null,
#    "pending":{"situation":"...","reason":"...","next_step":"..."}}
#
#   Crm::Ai::CuratorAuditPrompt.new(learning: learning_prompt, audit: audit_prompt).text(subject)
class Crm::Ai::CuratorAuditPrompt
  # Enough for the longest suggestions and rating their limits allow (about 2 characters
  # a token in Portuguese). Only what is written is charged.
  MAX_TOKENS = 2_400
  TEMPERATURE = 0.1
  # Of the company, and not only the 'Company' lines Crm::Ai::PendingAnalysis writes.
  PENDING_SPEAKERS = 'Every line that is not of the Customer was written by the company.'.freeze
  PENDING_FORMAT = "{\"pending\":#{Crm::Ai::PendingAnalysis::ANSWER_FORMAT}}".freeze

  # Each part is optional; pending: a Crm::Ai::PendingAnalysis.
  def initialize(learning: nil, audit: nil, pending: nil)
    @learning = learning
    @audit = audit
    @pending = pending
  end

  # subject: what the audit rates (nil without it).
  def text(subject = nil)
    jobs = jobs_for(subject)
    count, all = jobs.size == 3 ? ['three', 'the three'] : %w[two both]
    [
      "You read one customer service conversation of a company and do #{count} jobs with it, in a single answer.",
      *jobs.each_with_index.map { |(title, rules), index| "# Job #{index + 1}: #{title}\n\n#{rules}" },
      ["Answer only one JSON object with the keys of #{all} jobs: #{answer_format}.", *writing_rules].join(' '),
      Crm::Ai::SelfLearningPrompt::DATA_RULE,
      *@learning&.known_lists
    ].join("\n\n")
  end

  private

  # [title, rules] of each part.
  def jobs_for(subject)
    [(['knowledge', @learning.rules.join("\n\n")] if @learning),
     (['audit', @audit.rules(subject).join("\n\n")] if @audit),
     (['what is left to do', [*@pending.rules, PENDING_SPEAKERS].join("\n")] if @pending)].compact
  end

  def writing_rules
    [@learning ? @learning.answer_rules : 'Write in the language of the conversation.', @pending&.language_rule].compact
  end

  # {"items":...,"replies":[...],"scores":...,"rule":null}: the formats of the parts in one object.
  def answer_format
    formats = [(Crm::Ai::SelfLearningPrompt::ANSWER_FORMAT if @learning), (Crm::Ai::AuditPrompt::ANSWER_FORMAT if @audit),
               (PENDING_FORMAT if @pending)].compact
    "{#{formats.map { |format| format.delete_prefix('{').delete_suffix('}') }.join(',')}}"
  end
end
