# Ends a reading of many conversations (Curador, Auditor) when no AI of the account
# answers LIMIT of them in a row: the provider is down, asks to slow down or refuses
# every call without saying that it is the key or the credit (Crm::Ai::Result#stops_reading?).
# Going on would only mark the rest as failed, one by one. An answer starts the count again.
# Kept in the run, as a reading goes in batches (without a run, only in this object).
#
#   streak = Crm::Ai::FailureStreak.new(run)
#   streak.add(result.problem, at: conversation.updated_at) # => true when the reading stops here
#   streak.since                                             # => the time of the first one of the streak
class Crm::Ai::FailureStreak
  LIMIT = 10
  REASON = 'no_answer'.freeze
  KEY = 'unanswered'.freeze
  # About the text of one conversation: says nothing about the next one.
  OF_THE_CONVERSATION = %w[content_filtered context_too_long empty_reply].freeze

  def initialize(run)
    @run = run
    @own = {}
  end

  # problem: why there was no answer; nil: the AI answered.
  def add(problem, at: nil)
    return false if OF_THE_CONVERSATION.include?(problem.to_s)

    if problem.blank?
      details.delete(KEY)
      return false
    end

    details[KEY] = { 'count' => count + 1, 'since' => details.dig(KEY, 'since') || at&.iso8601(6) }
    count >= LIMIT
  end

  def any?
    count.positive?
  end

  def none?
    !any?
  end

  def since
    first = details.dig(KEY, 'since')
    first && Time.zone.parse(first)
  end

  private

  def count
    details.dig(KEY, 'count').to_i
  end

  # Always read from the run: save! replaces its Hash.
  def details
    @run ? @run.details : @own
  end
end
