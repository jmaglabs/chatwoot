# Which conversations an administrator sends to Crm::Ai::PendingAnalysis, and
# what that costs before it runs.
#   ids:        display ids picked in the conversation list (any status; they are
#               analysed again even with a recent result);
#   otherwise   the account's conversations with one of the statuses (open,
#               pending, snoozed), in the inboxes (all when empty), with their
#               last activity in the period (days of the account time zone, or period:, a range),
#               without the phone-call conversations, as on Atendimento.
#               again: false leaves out the ones whose result is newer than
#               their newest message.
# At most limit (never more than MAX_PER_RUN), newest activity first.
#
#   targets = Crm::Ai::PendingAnalysisTargets.new(account, inbox_ids: [15], since: Date.new(2026, 1, 1))
#   targets.count                       # how many match (may be more than MAX_PER_RUN)
#   targets.ids                         # conversation ids to queue
#   targets.estimate                    # [{ provider:, model:, default:, total_cents: }, ...]
#
# The estimate counts the characters the AI would read (the last 40 public
# messages, 600 characters each, plus the date and speaker of each line) at 3
# characters per token, plus the instructions and the answer of each call.
class Crm::Ai::PendingAnalysisTargets
  STATUSES = %w[open pending snoozed].freeze
  MAX_PER_RUN = 3000
  CHARS_PER_TOKEN = 3
  LINE_EXTRA_CHARS = 30
  SYSTEM_TOKENS = 700
  OUTPUT_TOKENS = 200

  attr_reader :limit

  # rubocop:disable Metrics/ParameterLists
  def initialize(account, ids: nil, inbox_ids: [], since: nil, until_date: nil, statuses: STATUSES, again: false, period: nil, limit: nil)
    @account = account
    @period = period
    @limit = (limit.presence || MAX_PER_RUN).to_i.clamp(1, MAX_PER_RUN)
    @display_ids = ids
    @inbox_ids = Array(inbox_ids)
    @since = since
    @until_date = until_date
    @statuses = (Array(statuses) & STATUSES).presence || STATUSES
    @again = again
  end
  # rubocop:enable Metrics/ParameterLists

  # The AI choices the account can use here: "Funções sem agente" first (the
  # default), then the suggested model of each provider with a key, then the
  # models of its AI agents. [{ provider:, model:, default: }]
  def self.model_options(account)
    ready = Crm::Ai::AccountProvider.ready_providers(account)
    agentless = Crm::Ai::AccountProvider.without_agent(account)
    options = []
    options << { provider: agentless.provider, model: agentless.model } if agentless.configured?
    ready.each do |slug|
      model = Crm::Ai::AccountProvider.default_model_for(slug)
      options << { provider: slug, model: model } if model.present?
    end
    CrmAiAgent.where(account_id: account.id, provider: ready).where.not(model: [nil, '']).distinct.pluck(:provider, :model)
              .each { |provider, model| options << { provider: provider, model: model } }
    options.uniq.each_with_index.map { |option, index| option.merge(default: index.zero?) }
  end

  # The option of the account with that provider and model, or the default one.
  def self.choice(account, provider: nil, model: nil)
    options = model_options(account)
    option = options.find { |item| item[:provider] == provider && item[:model] == model } if provider.present?
    option ||= options.first if provider.blank?
    option && Crm::Ai::AccountProvider.new(account, provider: option[:provider], model: option[:model])
  end

  def scope
    return selected if @display_ids

    list = Conversations::ChannelRule.without_phone(@account.conversations.where(status: @statuses, group_chat: false), @account)
    list = list.where(inbox_id: @inbox_ids) if @inbox_ids.any?
    list = list.where(last_activity_at: range) if range
    list = list.where.not(id: up_to_date) unless @again
    list
  end

  def count
    @count ||= scope.count
  end

  def ids
    @ids ||= scope.reorder(last_activity_at: :desc, id: :desc).limit(@limit).pluck(:id)
  end

  def estimate(options)
    input, output = tokens
    options.map do |option|
      option.merge(total_cents: Crm::Ai::Pricing.cost_cents(model: option[:model], input_tokens: input, output_tokens: output).to_f)
    end
  end

  # [input tokens, output tokens] of analysing every target once.
  def tokens
    queued = ids.size
    return [0, 0] if queued.zero?

    [(message_chars / CHARS_PER_TOKEN) + (SYSTEM_TOKENS * queued), OUTPUT_TOKENS * queued]
  end

  private

  def selected
    @account.conversations.where(display_id: @display_ids, group_chat: false)
  end

  def range
    return @period if @period
    return if @since.nil? && @until_date.nil?

    zone = ActiveSupport::TimeZone[Crm::Ai::Budget.timezone_for(@account)]
    from = @since && zone.local(@since.year, @since.month, @since.day)
    to = @until_date && zone.local(@until_date.year, @until_date.month, @until_date.day).end_of_day
    from..to
  end

  # Conversations whose result was made after their newest public message.
  def up_to_date
    newest = Message.unscoped.where(private: false, message_type: %i[incoming outgoing])
                    .where('messages.conversation_id = crm_ai_conversation_analyses.conversation_id')
                    .select(Message.arel_table[:id].maximum)
    CrmAiConversationAnalysis.where(account_id: @account.id).where.not(analyzed_at: nil)
                             .where("crm_ai_conversation_analyses.last_message_id >= (#{newest.to_sql})")
                             .select(:conversation_id)
  end

  def message_chars
    sql = <<~SQL.squish
      SELECT COALESCE(SUM(LEAST(LENGTH(COALESCE(recent.content, '')), :chars) + :extra), 0) FROM (
        SELECT messages.content, ROW_NUMBER() OVER (PARTITION BY messages.conversation_id ORDER BY messages.id DESC) AS position
        FROM messages
        WHERE messages.conversation_id IN (:ids) AND messages.private = FALSE AND messages.message_type IN (:types)
      ) recent WHERE recent.position <= :limit
    SQL
    types = Message.message_types.values_at('incoming', 'outgoing')
    query = ActiveRecord::Base.sanitize_sql([sql, { chars: Crm::Ai::PendingAnalysis::MESSAGE_CHARS, extra: LINE_EXTRA_CHARS, ids: ids,
                                                    types: types, limit: Crm::Ai::PendingAnalysis::HISTORY_LIMIT }])
    ActiveRecord::Base.connection.select_value(query).to_i
  end
end
