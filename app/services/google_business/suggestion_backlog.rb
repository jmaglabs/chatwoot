# The old reviews without an answer: how many and about how much the AI costs to write for
# them, and the run that does it after an administrator confirms (CrmAiBackgroundRun, kind
# 'google_review_replies', in Uso da IA > Em segundo plano). One run at a time per account.
# What it writes always waits for a person, whatever the mode of the profile.
#
#   details: total (what was confirmed), cap_cents, profile_id, cursor (the id of the last
#            review done: newest first), failed, stopped_*.
class GoogleBusiness::SuggestionBacklog
  KIND = 'google_review_replies'.freeze
  # The run stops when it costs more than this times the estimate.
  CAP = 1.3
  SAMPLE = 5
  # Usual length of an answer, with its JSON.
  OUTPUT_TOKENS = 200

  def initialize(account, profile_id: nil)
    @account = account
    @profile_id = profile_id.presence
  end

  def estimate(count = reviews.count)
    total = (per_review_cents * count).round(4)
    remaining = Crm::Ai::Budget.new(@account).remaining_cents&.to_f
    { count: count, total_cents: total, cap_cents: (total * CAP).round(4), remaining_cents: remaining,
      over_budget: !remaining.nil? && total > remaining, problem: GoogleBusiness::AiStatus.new(@account).problem }
  end

  # count: how many the person saw and confirmed; never more than that. nil when a run is
  # already going or there is nothing to write.
  def start!(count)
    run = @account.with_lock do
      count = [count, reviews.count].min
      next if count < 1 || current

      CrmAiBackgroundRun.create!(
        account: @account, kind: KIND, status: 'running', started_at: Time.current,
        details: { 'total' => count, 'cap_cents' => estimate(count)[:cap_cents], 'profile_id' => @profile_id }.compact
      )
    end
    GoogleBusiness::PrepareSuggestionsJob.perform_later(run.id) if run
    run
  end

  def cancel!
    run = current
    run&.with_lock { finish(run, CrmAiBackgroundRun::CANCELLED) if run.status == 'running' }
  end

  def finish(run, reason = nil)
    run.stop!(reason) if reason
    run.finish!
  end

  def current
    runs.where(status: 'running', updated_at: CrmAiBackgroundRun::STALE_AFTER.ago..).first
  end

  # The run going on, else the last one of the past day.
  def latest
    current || runs.where(started_at: 1.day.ago..).first
  end

  # The next ones of a run.
  def next_reviews(run, limit)
    left = run.details['total'].to_i - run.items_processed
    scope = run.details['cursor'] ? reviews.where(id: ...run.details['cursor']) : reviews
    scope.order(id: :desc).limit([left, limit].min.clamp(0, limit)).to_a
  end

  # Without the ones that just came, which the automatic work writes.
  def reviews
    scope = GoogleBusinessReview.shown.where(account_id: @account.id)
    scope = scope.where(google_business_profile_id: @profile_id) if @profile_id
    scope.without_suggestion.where.not(id: GoogleBusinessReview.new_for_ai.select(:id))
  end

  def self.payload(run)
    return if run.nil?

    cost = run.status == 'running' ? run.usages.sum(:cost_cents) : run.cost_cents
    profile_id = run.details['profile_id']&.to_i
    { profile_id: profile_id, profile_title: (GoogleBusinessProfile.where(account_id: run.account_id, id: profile_id).pick(:title) if profile_id),
      status: run.display_status, total: run.details['total'].to_i, processed: run.items_processed,
      created: run.items_created, stopped: run.stopped_code, skip_reason: run.skip_reason, error_code: run.error_code, cost_cents: cost.to_f,
      finished_at: run.finished_at&.to_i, waiting: waiting(run) }
  end

  # How many of the answers of this run still wait for a person. One without a text (failed)
  # is not an answer to approve. A review written again keeps its first row, so what counts is
  # the last change.
  def self.waiting(run)
    written = GoogleBusinessReviewSuggestion.where(status: %w[waiting unconfirmed], updated_at: run.started_at..,
                                                   created_at: ..(run.finished_at || Time.current))
    scope = GoogleBusinessReview.shown.where(account_id: run.account_id).awaiting_reply.where(id: written.select(:google_business_review_id))
    scope = scope.where(google_business_profile_id: run.details['profile_id']) if run.details['profile_id']
    scope.count
  end

  private

  def runs
    CrmAiBackgroundRun.where(account_id: @account.id, kind: KIND).order(id: :desc)
  end

  def per_review_cents
    @per_review_cents ||= begin
      main = Crm::Ai::AccountProvider.without_agent(@account)
      sample = reviews.order(id: :desc).limit(SAMPLE).includes(:account, :google_business_profile)
                      .map { |review| GoogleBusiness::ReplyWriter.new(review).input_chars }
      chars_per_token = Crm::Ai::ReadingTokens::TEXT_CHARS.fetch(main.provider.to_s, Crm::Ai::ReadingTokens::OTHER_TEXT_CHARS)
      input = sample.sum / (sample.size.nonzero? || 1) / chars_per_token
      Crm::Ai::Pricing.estimate_cents(model: main.model, input_tokens: input.round, output_tokens: OUTPUT_TOKENS + main.options.reasoning_tokens)
    end
  end
end
