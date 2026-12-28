# Checks one rule of a condition block on a conversation.
class Crm::Chatbots::Rules
  LABEL = %w[has has_not].freeze
  FIELD = %w[filled empty equals not_equals contains greater less].freeze
  BUSINESS_HOURS = %w[open closed].freeze
  INSTAGRAM_FOLLOW = %w[follows not_follows].freeze
  OPERATORS = { 'label' => LABEL, 'field' => FIELD, 'business_hours' => BUSINESS_HOURS,
                Crm::Chatbots::InstagramFollow::RULE => INSTAGRAM_FOLLOW }.freeze
  # The operators that compare with nothing.
  WITHOUT_VALUE = %w[filled empty].freeze

  def initialize(conversation)
    @conversation = conversation
  end

  def met?(rule)
    case rule['type']
    when 'label' then labels.include?(rule['label']) == (rule['operator'] == 'has')
    when 'field' then field_met?(rule['operator'], field_value(rule['field']), rule['value'])
    when 'business_hours' then open_now? == (rule['operator'] == 'open')
    when 'instagram_follow' then follows? == (rule['operator'] == 'follows')
    else false
    end
  end

  private

  def follows?
    Crm::Chatbots::InstagramFollow.new(@conversation).follows?
  end

  def labels
    @conversation.label_list
  end

  def field_value(field)
    Crm::Chatbots::Fields.new(@conversation).value(field)
  end

  # An inbox without business hours is always open.
  def open_now?
    !@conversation.inbox.out_of_office?
  end

  def field_met?(operator, actual, expected)
    case operator
    when 'filled', 'empty' then actual.blank? == (operator == 'empty')
    when 'equals', 'not_equals' then same?(actual, expected) == (operator == 'equals')
    when 'contains' then plain(actual).include?(plain(expected))
    else compare(operator, actual, expected)
    end
  end

  def same?(actual, expected)
    plain(actual) == plain(expected)
  end

  def plain(value)
    Crm::Followups::KeywordClassifier.normalize(value)
  end

  # Numbers as numbers, dates as dates.
  def compare(operator, actual, expected)
    left = comparable(actual)
    right = comparable(expected)
    return false if left.nil? || left.class != right.class

    operator == 'greater' ? left > right : left < right
  end

  def comparable(value)
    text = value.to_s.strip
    return Date.iso8601(text.first(10)) if text.match?(/\A\d{4}-\d{2}-\d{2}/)

    BigDecimal(text.tr(',', '.'), exception: false)
  rescue Date::Error
    nil
  end
end
