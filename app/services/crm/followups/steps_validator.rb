# Checks the step tree of a follow-up flow. Returns a list of
# `{ step_id:, message: }` hashes (step_id is nil for problems of the whole
# tree), with messages in the current locale, so the builder can show each
# problem on its step.
class Crm::Followups::StepsValidator
  include Crm::Followups::ClassifyReplyValidation

  MAX_STEPS = 50
  MAX_DEPTH = 5
  ID_FORMAT = /\A[A-Za-z0-9_-]{1,40}\z/
  WAIT_UNITS = { 'minutes' => 1.minute, 'hours' => 1.hour, 'days' => 1.day }.freeze
  MAX_WAIT_AMOUNT = 999
  MAX_WAIT = 90.days
  CONTENT_MAX = 4000
  VARIABLES = %w[contact.name contact.first_name agent.name inbox.name].freeze
  VARIABLE_PATTERN = /\{\{\s*([^{}]*?)\s*\}\}/
  CONDITION_RULES = %w[replied has_label in_stage conversation_status].freeze
  # "resolve" is out on purpose: it only stays in the flows that already had it
  # (see CrmFollowupFlow#new_resolve_errors).
  ACTION_KINDS = %w[move_stage add_label assign handoff_alert].freeze
  # Cases are opened by the AI only (user, 17/12/2026). Flows saved before keep
  # their "open a case" step: it runs as a handoff alert and is saved as one.
  LEGACY_ACTION_KINDS = { 'open_case' => 'handoff_alert' }.freeze
  LABEL_MAX = 255
  ALERT_TITLE_MAX = 160
  REPEAT_RANGE = (1..10)

  def self.wait_duration(config)
    return nil unless config.is_a?(Hash)

    unit = WAIT_UNITS[config['unit'].to_s]
    amount = integer(config['amount'])
    return nil if unit.nil? || amount.nil?

    amount * unit
  end

  def self.integer(value)
    return value if value.is_a?(Integer)
    return value.to_i if value.is_a?(String) && value.match?(/\A\d+\z/)

    nil
  end

  def initialize(steps, account_id:)
    @steps = steps
    @account_id = account_id
    @errors = []
  end

  def errors
    validate
    @errors
  end

  private

  def validate
    return add(nil, :steps_not_list) unless @steps.is_a?(Array)

    @tree = Crm::Followups::StepTree.new(@steps)
    count = count_steps(@steps)
    add(nil, :too_many_steps, max: MAX_STEPS) if count > MAX_STEPS
    add(nil, :too_deep, max: MAX_DEPTH) if @tree.max_depth > MAX_DEPTH
    @seen_ids = Hash.new(0)
    walk(@steps)
  end

  def count_steps(sequence)
    sequence.sum do |step|
      next 1 unless step.is_a?(Hash)

      1 + Crm::Followups::StepTree.children(step).sum { |_key, child| count_steps(child) }
    end
  end

  def walk(sequence)
    sequence.each_with_index do |step, index|
      next add(nil, :step_not_object) unless step.is_a?(Hash)

      validate_id(step)
      validate_step(step)
      add(step['id'], :end_not_last) if step['type'] == 'end' && index < sequence.size - 1
      Crm::Followups::StepTree.children(step).each { |pair| walk(pair.last) }
    end
  end

  def validate_id(step)
    id = step['id']
    return add(nil, :id_invalid) unless id.is_a?(String) && id.match?(ID_FORMAT)

    @seen_ids[id] += 1
    add(id, :id_duplicated, id: id) if @seen_ids[id] == 2
  end

  def validate_step(step)
    type = step['type'].to_s
    return add(step['id'], :type_invalid) unless Crm::Followups::StepTree::TYPES.include?(type)

    send("validate_#{type}", step)
  end

  def validate_wait(step)
    validate_duration(step['id'], step)
  end

  def validate_duration(id, config)
    config = {} unless config.is_a?(Hash)
    amount = self.class.integer(config['amount'])
    return add(id, :wait_amount, max: MAX_WAIT_AMOUNT) if amount.nil? || !amount.between?(1, MAX_WAIT_AMOUNT)
    return add(id, :wait_unit) unless WAIT_UNITS.key?(config['unit'].to_s)

    add(id, :wait_too_long) if self.class.wait_duration(config) > MAX_WAIT
  end

  def validate_send_message(step)
    content = step['content']
    return add(step['id'], :content_blank) unless content.is_a?(String) && content.strip.present?
    return add(step['id'], :content_too_long, max: CONTENT_MAX) if content.length > CONTENT_MAX

    unknown = content.scan(VARIABLE_PATTERN).flatten.reject { |name| VARIABLES.include?(name) }
    add(step['id'], :unknown_variable, name: unknown.first) if unknown.any?
  end

  def validate_condition(step)
    id = step['id']
    add(id, :branch_invalid) unless step['yes'].is_a?(Array) && step['no'].is_a?(Array)
    validate_condition_rule(id, step)
  end

  def validate_condition_rule(id, step)
    case step['rule'].to_s
    when 'replied' then nil
    when 'has_label' then validate_label(id, step['label'])
    when 'in_stage' then validate_stage(id, step)
    when 'conversation_status' then add(id, :status_invalid) unless Conversation.statuses.key?(step['status'].to_s)
    else add(id, :rule_invalid)
    end
  end

  def validate_action(step)
    id = step['id']
    case step['kind'].to_s
    when 'move_stage' then validate_stage(id, step)
    when 'add_label' then validate_label(id, step['label'])
    when 'assign' then validate_assignment(id, step)
    when 'resolve' then nil
    when 'handoff_alert', 'open_case' then add(id, :alert_title, max: ALERT_TITLE_MAX) unless text?(step['title'], ALERT_TITLE_MAX)
    else add(id, :action_kind_invalid)
    end
  end

  def validate_repeat(step)
    id = step['id']
    add(id, :repeat_target) unless @tree.repeat_targets(id).include?(step['target_step_id'].to_s)
    times = self.class.integer(step['max_times'])
    add(id, :repeat_max, min: REPEAT_RANGE.min, max: REPEAT_RANGE.max) unless times && REPEAT_RANGE.cover?(times)
  end

  def validate_end(_step); end

  def validate_label(id, label)
    add(id, :label_invalid) unless text?(label, LABEL_MAX) && label.match?(/\A[\p{L}\p{N}_-]+\z/)
  end

  def validate_stage(id, step)
    funnel_id = self.class.integer(step['funnel_id'])
    stage_id = self.class.integer(step['stage_id'])
    exists = funnel_id && stage_id &&
             CrmFunnelStage.joins(:funnel).exists?(id: stage_id, funnel_id: funnel_id, crm_funnels: { account_id: @account_id })
    add(id, :stage_invalid) unless exists
  end

  def validate_assignment(id, step)
    user_id = self.class.integer(step['user_id'])
    team_id = self.class.integer(step['team_id'])
    return add(id, :assign_target) if user_id.nil? == team_id.nil?

    if user_id
      add(id, :assign_user_invalid) unless AccountUser.exists?(account_id: @account_id, user_id: user_id)
    else
      add(id, :assign_team_invalid) unless Team.exists?(account_id: @account_id, id: team_id)
    end
  end

  # A non-blank string of up to `max` characters.
  def text?(value, max)
    value.is_a?(String) && value.strip.present? && value.length <= max
  end

  def add(step_id, key, **)
    @errors << { step_id: step_id, message: I18n.t("crm_followups.errors.steps.#{key}", **) }
    true
  end
end
