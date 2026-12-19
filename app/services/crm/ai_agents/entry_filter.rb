# Which new conversations an AI agent takes (CrmAiAgent#filters):
#
#   keywords            one of them in what the customer wrote (case and accents ignored)
#   include_labels      a label of the conversation or of the contact
#   exclude_labels
#   include_funnel_ids  an open card of the conversation or of the contact in the funnel
#   exclude_funnel_ids
#
# Each list that is filled must match; an exclusion always wins, and a contact
# without a card is never left out by exclude_funnel_ids. The filters only decide
# the entry: once the agent answered, since the conversation was last given
# back to the AI, it goes on. A conversation passed by another agent or by a
# router is not filtered, and an audio or a photo without text passes the keywords.
class Crm::AiAgents::EntryFilter
  LISTS = %w[keywords include_labels exclude_labels include_funnel_ids exclude_funnel_ids].freeze
  MAX_ITEMS = 20
  MAX_KEYWORD = 60
  # Messages of the customer read for the keywords (a burst counts as one).
  RECENT_MESSAGES = 10

  # The value as it is saved: only the lists that have something.
  def self.normalize(value)
    value = value.respond_to?(:to_unsafe_h) ? value.to_unsafe_h : value.to_h
    value = value.stringify_keys
    LISTS.each_with_object({}) do |list, result|
      items = Array(value[list]).map { |item| normalize_item(list, item) }.compact_blank.uniq.first(MAX_ITEMS)
      result[list] = items if items.any?
    end
  end

  def self.normalize_item(list, item)
    case list
    when 'keywords' then plain(item).squish.truncate(MAX_KEYWORD, omission: '')
    when /labels/ then item.to_s.strip.downcase
    else item.to_s.strip.match?(/\A\d+\z/) ? item.to_i : nil
    end
  end

  def self.plain(text)
    ActiveSupport::Inflector.transliterate(text.to_s.downcase)
  end

  def initialize(agent, conversation, message)
    @agent = agent
    @conversation = conversation
    @message = message
    @filters = agent.filters.to_h
  end

  def pass?
    return true if @filters.blank? || !entering?

    keywords? && labels? && funnels?
  end

  private

  # A new conversation for this agent: the inbox has no router, nobody passed it,
  # and the AI has not answered since it was last given back.
  def entering?
    return false if CrmAiRouter.for_inbox(@conversation.inbox).present?
    return false if CrmAiConversationAgent.exists?(conversation_id: @conversation.id)

    !Crm::AiAgents.outbound_rows(@conversation).counting.exists?(['crm_outbound_messages.created_at > ?', released_at || Time.zone.at(0)])
  end

  def released_at
    CrmAiHandoff.where(conversation_id: @conversation.id, status: 'released').maximum(:released_at)
  end

  def keywords?
    keywords = Array(@filters['keywords'])
    return true if keywords.empty?

    texts = recent_texts
    texts.empty? || texts.any? { |text| keywords.any? { |word| text.include?(word) } }
  end

  # Only the messages with text: an audio or a photo alone passes.
  def recent_texts
    scope = @conversation.messages.incoming.where(private: false).where(id: ..@message.id)
    scope = scope.where('messages.created_at > ?', released_at) if released_at
    scope.order(id: :desc).limit(RECENT_MESSAGES).pluck(:content).compact_blank.map { |text| self.class.plain(text) }
  end

  def labels?
    labels = (@conversation.label_list + Array(@conversation.contact&.label_list)).map(&:downcase)
    included = Array(@filters['include_labels'])
    return false if labels.intersect?(Array(@filters['exclude_labels']))

    included.empty? || labels.intersect?(included)
  end

  def funnels?
    funnel_ids = open_card_funnel_ids
    included = Array(@filters['include_funnel_ids'])
    return false if funnel_ids.intersect?(Array(@filters['exclude_funnel_ids']))

    included.empty? || funnel_ids.intersect?(included)
  end

  def open_card_funnel_ids
    return [] if Array(@filters['include_funnel_ids']).empty? && Array(@filters['exclude_funnel_ids']).empty?

    cards = CrmTask.open_tasks.where(account_id: @conversation.account_id, conversation_id: @conversation.id)
    cards = cards.or(CrmTask.open_tasks.where(account_id: @conversation.account_id, contact_id: @conversation.contact_id)) if @conversation.contact_id
    cards.distinct.pluck(:funnel_id)
  end
end
