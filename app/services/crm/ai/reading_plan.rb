# A reading of a period (Equipe de IA > Curador > Analisar com IA) that learns and/or rates
# and also finds what is left to do (Crm::Ai::PendingAnalysis): which conversations, in
# one list with one limit, one cost and one start.
#   together: read by both, with the same AI: one call does it all (Crm::Ai::PendingPart);
#   apart:    only to find what is left to do (nothing new to learn or rate), or the
#             reading uses another AI: a call of its own when the reading ends
#             (Crm::Ai::PendingAnalysisRun.take_over!), within the same ceiling.
#
#   plan = Crm::Ai::ReadingPlan.new(account, reading: targets, pending: pending_targets, choice: provider, limit: 100)
#   plan.count            # => conversations, each one counted once
#   plan.estimate         # => Crm::Ai::SelfLearningEstimate#payload of all of it
#   plan.start!(user: user)
class Crm::Ai::ReadingPlan
  attr_reader :choice

  # reading: Crm::Ai::SelfLearningTargets (or AuditTargets); pending: Crm::Ai::PendingAnalysisTargets;
  # choice: the Crm::Ai::AccountProvider of what is left to do (nil: none can be used);
  # limit: at most that many conversations, the newest first (nil: all).
  # rubocop:disable Metrics/ParameterLists
  def initialize(account, reading:, pending:, choice:, only: nil, limit: nil)
    @account = account
    @all_reading = reading
    @all_pending = pending
    @choice = choice
    @only = only
    @limit = limit
  end
  # rubocop:enable Metrics/ParameterLists

  def count
    chosen.size
  end

  # Without the limit.
  def available
    everything.size
  end

  def reading_ids
    @reading_ids ||= chosen.select { |id| to_read.key?(id) }
  end

  def pending_ids
    @pending_ids ||= chosen.select { |id| to_find.key?(id) }
  end

  def together
    @together ||= same_ai? ? reading_ids & pending_ids : []
  end

  def apart
    @apart ||= pending_ids - together
  end

  # The conversations of the reading itself.
  def reading
    @reading ||= @all_reading.within(reading_ids.size)
  end

  def estimate
    @estimate ||= Crm::Ai::SelfLearningEstimate.new(@account, only: @only, sample: reading.sample)
                                               .payload(reading_ids.size, extra_cents: pending_cents).merge(count: count)
  end

  # What the run remembers of this part.
  def details
    { 'provider' => @choice.provider, 'model' => @choice.model, 'total' => pending_ids.size, 'together' => together.size }
  end

  # With nothing to learn or rate, only the analysis of what is left to do.
  def start!(user: nil)
    return Crm::Ai::SelfLearningRequest.start!(@account, reading, user: user, only: @only, plan: self) if reading_ids.any?

    Crm::Ai::PendingAnalysisRun.start!(@account, pending_ids, choice: @choice, user: user, cap_cents: estimate[:cap_cents]) ||
      raise(Crm::Ai::SelfLearningRequest::Busy)
  end

  private

  # id => last activity, the newest first, as the reading goes.
  def to_read
    @to_read ||= newest(@all_reading.scope).to_h
  end

  def to_find
    @to_find ||= newest(@all_pending.scope).to_h
  end

  def newest(scope)
    scope.reorder(last_activity_at: :desc, id: :desc).pluck(:id, :last_activity_at)
  end

  def everything
    @everything ||= to_find.merge(to_read)
  end

  def chosen
    @chosen ||= everything.sort_by { |id, at| [at, id] }.reverse.first(@limit || everything.size).map(&:first)
  end

  def pending_cents
    return 0 if @choice.nil?

    parts = [Crm::Ai::PendingTokens.along(together, @choice.provider), Crm::Ai::PendingTokens.alone(apart)]
    input, output = parts.transpose.map(&:sum)
    Crm::Ai::Pricing.estimate_cents(model: @choice.model, input_tokens: input, output_tokens: output).to_f
  end

  # Whether the AI chosen for this part is the one that reads: the main AI of the account.
  def same_ai?
    main = Crm::Ai::AccountProvider.without_agent(@account)
    @choice.present? && [@choice.provider, @choice.model] == [main.provider, main.model]
  end
end
