# Texts, fields and records of the account that the blocks of a flow use (see
# Crm::Chatbots::BlockValidation).
module Crm::Chatbots::ContentValidation
  TEXT_MAX = 4000
  VALUE_MAX = 1000

  private

  def check_rule(block, rule)
    operators = Crm::Chatbots::Rules::OPERATORS[rule['type']]
    return add(block['id'], :rule) unless operators&.include?(rule['operator'])

    case rule['type']
    when 'label' then check_label(block, rule['label'])
    when 'field' then check_field_rule(block, rule)
    end
  end

  def check_field_rule(block, rule)
    return add(block['id'], :field) unless field_known?(rule['field'])
    return if Crm::Chatbots::Rules::WITHOUT_VALUE.include?(rule['operator'])

    add(block['id'], :rule_value) unless rule['value'].is_a?(Numeric) || text?(rule['value'], VALUE_MAX)
  end

  def check_set_field(block, action)
    return add(block['id'], :field) unless field_known?(action['field'])

    value = action['value']
    value.is_a?(String) && value.present? ? check_text(block, value, max: VALUE_MAX) : check_plain_value(block, value)
  end

  def check_plain_value(block, value)
    add(block['id'], :field_value) unless value.is_a?(Numeric) || value.in?([true, false])
  end

  def check_stage(block, action)
    found = CrmFunnelStage.joins(:funnel).exists?(id: action['stage_id'], funnel_id: action['funnel_id'], crm_funnels: { account_id: @account.id })
    add(block['id'], :stage) unless found
  end

  def check_set_team(block, action)
    add(block['id'], :team) unless action['team_id'].is_a?(Integer) && Team.exists?(id: action['team_id'], account_id: @account.id)
  end

  def check_followup(block, action)
    found = action['followup_id'].is_a?(Integer) && CrmFollowupFlow.exists?(id: action['followup_id'], account_id: @account.id)
    add(block['id'], :followup) unless found
  end

  def check_label(block, label)
    add(block['id'], :label) unless label.is_a?(String) && label_titles.include?(label)
  end

  def label_titles
    @label_titles ||= @account.labels.pluck(:title).to_set
  end

  def check_field(block, field, answer_type)
    accepted = Crm::Chatbots::Fields::CONTACT_ANSWERS[field] || Crm::Chatbots::Fields::ANSWERS[field_types[field]]
    return add(block['id'], :field) if accepted.nil?

    add(block['id'], :field_type) unless accepted.include?(answer_type)
  end

  def field_known?(field)
    Crm::Chatbots::Fields::CONTACT.include?(field) || field_types.key?(field)
  end

  def field_types
    @field_types ||= Crm::Chatbots::Fields.custom_types(@account.id)
  end

  def check_text(block, text, max: TEXT_MAX, required: false)
    return (add(block['id'], :text_blank) if required) if text.blank?
    return add(block['id'], :text_too_long, max: max) unless text?(text, max)

    unknown = text.scan(Crm::Followups::StepsValidator::VARIABLE_PATTERN).flatten.find { |name| !variable?(name) }
    add(block['id'], :variable, name: unknown) if unknown
  end

  def variable?(name)
    Crm::Chatbots::Template::VARIABLES.include?(name) || field_types.key?(name)
  end
end
