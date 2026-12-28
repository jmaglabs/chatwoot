# The reading of a period asked by a person (Crm::Ai::SelfLearningRequest), in
# batches: Crm::Ai::DailyReadingJob calls perform and queues the next batch while
# more? is true. Reads the newest first and never more than the person confirmed
# (requested). Each conversation is tried once: the run remembers the last one
# (cursor_at, cursor_id) and CrmAiLearningRead the ones read, so a reading cut
# short by a deploy goes on from there and nothing is charged twice.
#
# details['only']: 'learn' reads without rating; 'evaluate' only rates, with its
# own conversations (Crm::Ai::AuditTargets) and the prompt of the daily audit, and what
# the Curador still has to learn from them stays to be read. None: both, in one call.
#
# A request that also finds what is left to do in the conversations (details['pending'], see
# Crm::Ai::ReadingPlan) does it in the same call (Crm::Ai::PendingPart).
#
# Stops when a person cancels it, when the AI of the account is blocked (switch, monthly
# limit), at the first call the provider refuses for its key or for lack of credit, after
# many in a row without an answer (Crm::Ai::FailureStreak), when the part asked for is turned
# off, or when what it spent reaches the ceiling of the estimate (cap_cents, see
# Crm::Ai::SelfLearningEstimate).
class Crm::Ai::SelfLearningPeriod
  def initialize(run)
    @run = run
    @account = run.account
    @more = false
  end

  def more?
    @more
  end

  def perform(batch:, **)
    return @run.stop!('off') unless on?

    amount = [batch, left].min
    @more = read_batch(amount) if amount.positive?
    # Also cancelled while the last one was read: nothing else starts from here.
    cancel if !@more && cancelled?
  end

  private

  # Always from the run: save! replaces the Hash, and a copy kept here would lose
  # the cursor from the second conversation on.
  def details
    @run.details
  end

  def rates_only?
    details['only'] == Crm::Ai::SelfLearningRequest::EVALUATE
  end

  def on?
    rates_only? ? audit.on? : CrmAiSetting.for(@account).self_learning_enabled?
  end

  # Whether there is more to read.
  def read_batch(amount)
    conversations = targets.batch(amount, after: cursor)
    conversations.all? { |conversation| go_on? && read(conversation) } && conversations.size == amount && left.positive?
  end

  # A cancelled reading stops too (see perform).
  def go_on?
    return stop('cost_cap') if over_cap?

    !cancelled?
  end

  # false: the reading stops here.
  def read(conversation)
    outcome = rates_only? ? audit.rate(conversation, run: @run) : learning.learn(conversation, run: @run)
    return stop(outcome.reason) if outcome.status == :stop

    unanswered = count(outcome)
    details['cursor_at'] = conversation.last_activity_at.iso8601(6)
    details['cursor_id'] = conversation.id
    # Saved as it goes, so the card shows the progress and a cut loses nothing.
    @run.save!
    unanswered ? stop(Crm::Ai::FailureStreak::REASON) : true
  end

  # One read, or one skipped (it left the reading meanwhile, or the AI did not answer).
  # true: many in a row without an answer.
  def count(outcome)
    if outcome.status == :ok
      @run.items_processed += 1
      @run.items_created += outcome.created
    else
      @run.add_detail(:skipped)
      return false unless outcome.reason

      @run.add_detail(:failed)
    end
    streak.add(outcome.reason)
  end

  def stop(reason)
    @run.stop!(reason)
    false
  end

  # A person cancelled it (Crm::Ai::SelfLearningRequest.cancel!), maybe in the middle of this batch.
  def cancelled?
    CrmAiBackgroundRun.exists?(id: @run.id, skip_reason: CrmAiBackgroundRun::CANCELLED)
  end

  def cancel
    @run.reload
    @run.skip_reason = nil
    @run.add_detail(:cancelled)
    @run.stop!(CrmAiBackgroundRun::CANCELLED)
  end

  def left
    details['requested'].to_i - @run.items_processed - details['skipped'].to_i
  end

  def over_cap?
    cap = details['cap_cents'].to_f
    cap.positive? && @run.usages.sum(:cost_cents).to_f >= cap
  end

  def cursor
    [Time.zone.parse(details['cursor_at']), details['cursor_id']] if details['cursor_at']
  end

  def streak
    @streak ||= Crm::Ai::FailureStreak.new(@run)
  end

  def learning
    @learning ||= Crm::Ai::SelfLearning.new(@account, rates: details['only'] != Crm::Ai::SelfLearningRequest::LEARN)
  end

  def audit
    @audit ||= Crm::Ai::AuditPart.new(@account)
  end

  def targets
    Crm::Ai::SelfLearningRequest.targets(@account, only: details['only'], range: range, inbox_id: details['inbox_ids'] || details['inbox_id'])
  end

  def range
    since = details['since'] && Time.zone.parse(details['since'])
    Range.new(since, Time.zone.parse(details['until']), details['exclude_end'].present?)
  end
end
