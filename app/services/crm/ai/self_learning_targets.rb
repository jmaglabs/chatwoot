# The conversations a request to the Curador de conhecimento would read: with a
# reply written by a person (also imported ones, see Crm::Ai::SelfLearning.human_replies),
# with the last activity in the period (nil: any time) and, optionally, of some
# inboxes (inbox_id: one id or a list).
# Left out: the ones read since their last activity (CrmAiLearningRead) and, from
# before that table, the ones whose suggestion is newer than their last activity.
# The newest first; limit: at most that many (nil: all of the period).
#
#   targets = Crm::Ai::SelfLearningTargets.new(account, range: 7.days.ago..Time.current, inbox_id: 15, limit: 100)
#   targets.count # => 120, all of the period
#   targets.size  # => 100, how many one request reads
#   targets.batch(10, after: [last_activity_at, id]) # => the next 10 conversations
class Crm::Ai::SelfLearningTargets
  # Periods of the card (days back from today); 'custom' has a first and a last
  # day, and 'all' has no start.
  DAYS = %w[7 30 90].freeze
  CUSTOM = 'custom'.freeze
  ALL = 'all'.freeze
  DEFAULT_PERIOD = '30'.freeze

  attr_reader :range, :inbox_ids

  # The period of the card in the account time zone; nil when it is not valid
  # (another period, or dates missing, inverted or in the future).
  def self.range_for(period, account, from: nil, to: nil, now: Time.current)
    local = now.in_time_zone(Crm::AiTeam.timezone(account))
    return custom_range(local, from, to) if period.to_s == CUSTOM
    return Range.new(nil, local) if period.to_s == ALL
    return unless DAYS.include?(period.to_s)

    (local.beginning_of_day - (period.to_i - 1).days)..local
  end

  def self.custom_range(local, from, to)
    first = Date.iso8601(from.to_s)
    last = Date.iso8601(to.to_s)
    return if first > last || first > local.to_date

    first.in_time_zone(local.time_zone)..[last.in_time_zone(local.time_zone).end_of_day, local].min
  rescue Date::Error
    nil
  end
  private_class_method :custom_range

  def initialize(account, range: nil, inbox_id: nil, limit: nil)
    @account = account
    @range = range
    @inbox_ids = Array(inbox_id).compact_blank.map(&:to_i)
    @limit = limit
  end

  def count
    @count ||= scope.count
  end

  # How many one request reads.
  def size
    [count, @limit].compact.min
  end

  # The next ones to read, the newest first; after: the last one tried ([last_activity_at, id]).
  def batch(amount, after: nil)
    rows = scope
    rows = rows.where('(conversations.last_activity_at, conversations.id) < (?, ?)', *after) if after
    rows.reorder(last_activity_at: :desc, id: :desc).limit(amount).to_a
  end

  # Their text, for the estimate.
  def sample
    @sample ||= Crm::Ai::ReadingSample.new(scope.reorder(last_activity_at: :desc, id: :desc).limit(@limit))
  end

  # The ones where the customer never wrote: read to learn, but not rated.
  def no_customer
    sample.no_customer
  end

  # Still worth reading (nothing new since the last read).
  def include?(conversation_id)
    scope.exists?(id: conversation_id)
  end

  # The same conversations, at most so many of them.
  def within(limit)
    self.class.new(@account, range: @range, inbox_id: @inbox_ids, limit: limit)
  end

  def scope
    rows = @account.conversations.where(group_chat: false)
    rows = rows.where(Crm::Ai::SelfLearning.human_replies(@account).where('messages.conversation_id = conversations.id').arel.exists)
    rows = rows.where(last_activity_at: @range) if @range
    rows = rows.where(inbox_id: @inbox_ids) if @inbox_ids.any?
    rows.where.not(read_since_last_activity.arel.exists).where.not(suggested_since_last_activity.arel.exists)
  end

  private

  def read_since_last_activity
    CrmAiLearningRead.where('crm_ai_learning_reads.conversation_id = conversations.id')
                     .where('crm_ai_learning_reads.read_at >= conversations.last_activity_at')
  end

  def suggested_since_last_activity
    CrmKnowledgeSuggestion.where(account_id: @account.id).where.not(kind: 'instruction')
                          .where('crm_knowledge_suggestions.source_conversation_id = conversations.id')
                          .where('crm_knowledge_suggestions.created_at >= conversations.last_activity_at')
  end
end
