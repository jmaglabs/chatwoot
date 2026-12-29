# How Crm::Ai::DailyAudit saves what it rated: one CrmAiAuditReview for each
# conversation or call, with its score or with why it has none, counted in the run.
module Crm::Ai::DailyAuditReviews
  # What a new rating replaces in a review rated again.
  BLANK_RATING = { score: nil, scores: {}, summary: nil, improvement: nil, excerpt: nil }.freeze
  NO_ANSWER = 'no_answer'.freeze
  NOT_READ = [NO_ANSWER, Crm::Ai::DailyAuditCalls::AUDIO_REFUSED].freeze

  private

  # limit: the most tokens the answer could have.
  def store(subject, result, limit)
    answer = result.ok? ? prompt.parse(result.content) : nil
    score = answer && prompt.weighted(answer[:scores])
    return save_unrated(subject, unrated_reason(result, limit)) if score.nil?

    kept = save(subject, status: 'rated', score: score, **answer.slice(:scores, :summary, :improvement, :excerpt))
    return save_unrated(subject, 'not_saved') if kept == false

    @run&.add_detail(subject.channel == 'call' ? :calls : :conversations)
    suggest_rule(subject, answer[:rule])
  end

  # Without a score: no criterion applies, or an error with its technical reason
  # (only a count in the run, never the text). One the AI did not answer or hear does not count as read.
  def save_unrated(subject, reason)
    if reason == Crm::Ai::AuditPrompt::NOT_APPLICABLE
      save(subject, status: 'not_applicable')
      return @run&.add_detail(:not_applicable)
    end

    saved = @saved
    save(subject, status: 'error')
    if NOT_READ.include?(reason)
      @saved = saved
    else
      # Read and paid for: it does not come back every day to fail again.
      finish_wait(subject)
    end
    @run&.add_detail(:errors)
    @run&.add_error_reason(reason)
  end

  # Why an answer has no score: no answer, cut at the limit, or Crm::Ai::AuditPrompt#problem.
  def unrated_reason(result, limit)
    return NO_ANSWER unless result.ok?

    problem = prompt.problem(result.content)
    cut = problem != Crm::Ai::AuditPrompt::NOT_APPLICABLE && result.usage&.output_tokens.to_i >= limit
    cut ? 'truncated' : problem
  end

  def suggest_rule(subject, rule)
    return unless subject.handled_by == 'ai' && rules.suggest(subject, rule)

    @suggested += 1
    @run&.add_detail(:instruction)
  end

  # A call without a text to rate: only its data, no score. reason: why its recording gave no text.
  def save_call_data(subject, reason = nil)
    return true if subject.call_data.nil?

    subject.call_data = subject.call_data.merge('reason' => reason) if reason
    save(subject, status: CrmAiAuditReview::NO_TRANSCRIPT)
    @run&.add_detail(:no_transcript)
    true
  end

  # Not counted as read (no AI call), so it takes no place of the daily limit.
  def save_no_customer(subject)
    saved = @saved
    save(subject, status: 'no_customer')
    @run&.add_detail(:no_customer) if @saved > saved
    @saved = saved
    true
  end

  # A new review, or a new rating of a review that failed, had no text or is marked to be rated again. A
  # failed new rating keeps the old one (and its mark). false: the review is not
  # valid, an error of this conversation only (the reading goes on with the next one).
  def save(subject, status:, **attributes)
    review = CrmAiAuditReview.find_or_initialize_by(account_id: @account.id, report_date: @date, subject: subject.record)
    return if review.persisted? && keeps?(review, status)

    review.update!(conversation: subject.conversation, agent_id: subject.agent_id, crm_ai_agent: subject.crm_ai_agent,
                   handled_by: subject.handled_by, channel: subject.channel, call_data: subject.call_data || {}, status: status,
                   since: subject.since, reaudit_requested_at: nil, **BLANK_RATING, **attributes)
    finish_wait(subject) unless status == 'error'
    @saved += 1
  rescue ActiveRecord::RecordNotUnique
    nil
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.error("[Crm::Ai::DailyAudit] account #{@account.id}, #{subject.record.class.name} #{subject.record.id}: #{e.message}")
    false
  end

  def keeps?(review, status)
    status == 'error' || (review.settled? && review.status != CrmAiAuditReview::NO_TRANSCRIPT)
  end

  def finish_wait(subject)
    subjects.finish_wait!(subject.record) if subject.channel == 'conversation'
  end
end
