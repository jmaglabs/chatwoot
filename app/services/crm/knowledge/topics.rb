# The topics of a file waiting to be confirmed, kept in
# CrmKnowledgeFile#topics_draft:
#
#   { 'status' => 'working' | 'ready' | 'failed', 'failure' => code, 'token' => hex,
#     'next' => first line not read, 'total' => lines, 'attempts' => on this window,
#     'topics' => [{ 'title', 'subject', 'content' }], 'run_id' => CrmAiBackgroundRun }
#
# The AI reads one window of the file per job (Crm::Knowledge::TopicsStep), so a
# deploy or a failure never pays twice for what was already read. Nothing here
# changes what the agents read, and nothing is erased.
module Crm::Knowledge::Topics
  FEATURE = 'knowledge_organization'.freeze
  RUN_KIND = 'knowledge_topics'.freeze
  WORKING = 'working'.freeze
  READY = 'ready'.freeze
  FAILED = 'failed'.freeze
  MAX_ATTEMPTS = 3
  STALE_AFTER = 10.minutes
  # For the estimate: rules of each call and what comes back.
  PROMPT_TOKENS = 700
  ANSWER_TOKENS = 1_500

  module_function

  def new_draft
    { 'status' => WORKING, 'token' => SecureRandom.hex(8), 'next' => 0, 'attempts' => 0, 'topics' => [] }
  end

  # false once the person cancelled or started again.
  def waiting?(draft, token)
    draft.present? && draft['status'] == WORKING && draft['token'] == token
  end

  def enqueue(file)
    file.reload
    token = file.topics_draft&.fetch('token', nil)
    Crm::Knowledge::TopicsJob.perform_later(file.id, token) if file.topics_draft&.fetch('status', nil) == WORKING
  rescue ActiveRecord::RecordNotFound
    nil
  end

  # Asked by a person: starts, or goes on from where a failure stopped. false when the file is not in a state for it.
  def start(file)
    started = file.with_lock do
      next false unless file.organizable? && file.topics_draft&.fetch('status', nil) != WORKING

      file.update!(topics_draft: resumed(file.topics_draft))
      true
    end
    enqueue(file) if started
    started
  end

  def resumed(draft)
    return new_draft unless draft&.fetch('status', nil) == FAILED

    draft.except('failure', 'run_id').merge(new_draft.slice('status', 'token', 'attempts'))
  end

  def discard(file)
    file.with_lock { file.update!(topics_draft: nil) }
  end

  # A job lost in a deploy or a crash.
  def resume_stale
    CrmKnowledgeFile.organizing.where(updated_at: ..STALE_AFTER.ago).find_each do |file|
      file.touch # rubocop:disable Rails/SkipsModelValidations
      enqueue(file)
    end
  end

  # What separating this file costs about, on the main AI of the account. cents is nil without one.
  def estimate(file)
    provider = Crm::AiTeam.provider_for(file.account)
    calls = (file.chars.to_f / Crm::Knowledge::TopicLines::WINDOW).ceil.clamp(1, nil)
    input = (file.chars / Crm::Ai::Client::CHARS_PER_TOKEN) + (calls * PROMPT_TOKENS)
    cents = provider && Crm::Ai::Pricing.estimate_cents(model: provider.model, input_tokens: input, output_tokens: calls * ANSWER_TOKENS)
    { calls: calls, cost_cents: cents&.to_f }
  end

  # For the screen: never the texts.
  def summary(draft)
    return if draft.blank?

    { status: draft['status'], failure: draft['failure'], count: Array(draft['topics']).size,
      done: draft['next'].to_i, total: draft['total'].to_i }
  end
end
