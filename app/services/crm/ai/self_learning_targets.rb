# The conversations a request to the Curador de conhecimento would read: with a
# reply written by a person (also imported ones, see Crm::Ai::SelfLearning.human_replies),
# with activity in the period (nil: the whole history) and, optionally, of one inbox.
# Left out: the ones read since their last activity (CrmAiLearningRead) and, from
# before that table, the ones whose suggestion is newer than their last activity.
# The newest first, at most MAX_PER_RUN in one request.
#
#   targets = Crm::Ai::SelfLearningTargets.new(account, range: 7.days.ago..Time.current, inbox_id: 15)
#   targets.count # => 120
#   targets.ids   # => [981, 975, ...]
class Crm::Ai::SelfLearningTargets
  MAX_PER_RUN = 500
  # Periods of the screen (days back from today; 'all': the whole history).
  PERIODS = %w[7 30 90 365 all].freeze

  attr_reader :range, :inbox_id

  # The period of the screen in the account time zone (nil: the whole history).
  def self.range_for(period, account, now: Time.current)
    return if period.to_s == 'all'

    days = PERIODS.include?(period.to_s) ? period.to_i : 7
    local = now.in_time_zone(Crm::AiTeam.timezone(account))
    (local.beginning_of_day - (days - 1).days)..local
  end

  def initialize(account, range: nil, inbox_id: nil)
    @account = account
    @range = range
    @inbox_id = inbox_id.presence&.to_i
  end

  def count
    @count ||= scope.count
  end

  # The ones one request reads, the newest first.
  def ids
    @ids ||= scope.reorder(last_activity_at: :desc, id: :desc).limit(MAX_PER_RUN).pluck(:id)
  end

  # Still worth reading (nothing new since the last read).
  def include?(conversation_id)
    scope.exists?(id: conversation_id)
  end

  private

  def scope
    rows = @account.conversations.where(Crm::Ai::SelfLearning.human_replies(@account)
                                                              .where('messages.conversation_id = conversations.id').arel.exists)
    rows = rows.where(last_activity_at: @range) if @range
    rows = rows.where(inbox_id: @inbox_id) if @inbox_id
    rows.where.not(read_since_last_activity.arel.exists).where.not(suggested_since_last_activity.arel.exists)
  end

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
