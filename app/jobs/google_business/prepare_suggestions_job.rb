# Has the AI write for the old reviews of a run (GoogleBusiness::SuggestionBacklog), a few at a
# time, and queues itself again until none is left, an administrator cancels, the cost gets to
# its ceiling or the AI is blocked for the account. The run keeps where it is after each review,
# also after a failure: none is asked twice.
class GoogleBusiness::PrepareSuggestionsJob < ApplicationJob
  queue_as :low

  BATCH = 10
  PAUSE = 5.seconds
  SLOW_DOWN = 60.seconds
  MAX_SLOW_DOWNS = 30

  def perform(run_id)
    @run = CrmAiBackgroundRun.find_by(id: run_id, kind: GoogleBusiness::SuggestionBacklog::KIND, status: 'running')
    prepare if @run
  rescue StandardError => e
    @run&.with_lock { @run.finish!(error: e) if @run.status == 'running' }
    raise
  end

  private

  def prepare
    @backlog = GoogleBusiness::SuggestionBacklog.new(@run.account, profile_id: @run.details['profile_id'])
    reviews = @backlog.next_reviews(@run, BATCH)
    return finish if reviews.empty?

    outcome = CrmAiBackgroundRun.within(@run) { write_all(reviews) }
    GoogleBusinessReview.broadcast(@run.account)
    self.class.set(wait: outcome == :slow_down ? SLOW_DOWN : PAUSE).perform_later(@run.id) unless outcome == :stopped
  end

  # nil, :slow_down or :stopped.
  def write_all(reviews)
    reviews.each do |review|
      return stop('cost_cap') if over_cap?

      outcome = write(review)
      return outcome if outcome
    end
    nil
  end

  def write(review)
    result = ask(review)
    if result
      return stop(result.problem) if result.stops_reading?
      return slow_down if GoogleBusiness::SuggestedReply.try_later?(result)
    end
    record(review, result)
  end

  # nil when somebody answered or wrote it in the meantime. An error in one review says nothing
  # about the next one.
  def ask(review)
    GoogleBusiness::SuggestedReply.new(review).perform
  rescue ActiveRecord::ActiveRecordError => e
    Rails.logger.error("[GoogleBusiness] suggestion of review #{review.id} not saved (#{e.class})")
    update_run { @run.add_detail(:failed) }
    nil
  end

  def record(review, result)
    no_answer = false
    going_on = update_run do
      @run.items_processed += 1
      @run.details['cursor'] = review.id
      if result
        count(review)
        no_answer = Crm::Ai::FailureStreak.new(@run).add(result.problem)
      end
    end
    return :stopped unless going_on

    stop(Crm::Ai::FailureStreak::REASON) if no_answer
  end

  def count(review)
    if GoogleBusinessReviewSuggestion.exists?(google_business_review_id: review.id, status: 'waiting')
      @run.items_created += 1
    else
      @run.add_detail(:failed)
    end
  end

  def slow_down
    going_on = update_run { @run.add_detail(:slow_downs) }
    return :stopped unless going_on

    @run.details['slow_downs'] > MAX_SLOW_DOWNS ? stop(Crm::Ai::FailureStreak::REASON) : :slow_down
  end

  # Under a lock: an administrator may cancel at the same time. false when they did.
  def update_run
    @run.with_lock do
      next false unless @run.status == 'running'

      yield
      @run.save!
    end
  end

  def stop(reason)
    finish(reason)
    :stopped
  end

  def finish(reason = nil)
    @run.with_lock { @backlog.finish(@run, reason) if @run.status == 'running' }
    GoogleBusinessReview.broadcast(@run.account)
  end

  def over_cap?
    cap = @run.details['cap_cents'].to_f
    cap.positive? && @run.usages.sum(:cost_cents).to_f >= cap
  end
end
