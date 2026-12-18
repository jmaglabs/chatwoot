# Shared parsing of card attributes for the board and the conversation sidebar.
module CrmTaskParams
  extend ActiveSupport::Concern

  class InvalidParam < StandardError; end

  included do
    rescue_from CrmTaskParams::InvalidParam, with: :render_invalid_task_param
  end

  private

  def render_invalid_task_param(error)
    render_crm_error(error.message)
  end

  def assign_task_attributes(task)
    %w[title description].each { |key| task[key] = params[key] if params.key?(key) }
    task.priority = task_priority_param if params.key?(:priority)
    task.due_at = task_due_at_param if params.key?(:due_at)
    task.conversation = task_conversation_param if params.key?(:conversation_display_id)
    assign_task_sale(task)
  end

  # Who owns the card and its value (Valor, R$): what CRM > Metas counts.
  def assign_task_sale(task)
    task.assignee_id = params[:assignee_id].presence if params.key?(:assignee_id)
    task.value_cents = task_value_cents_param if params.key?(:value_cents)
  end

  def task_priority_param
    value = params[:priority].to_s
    return nil if value.blank? || value == 'none'
    raise InvalidParam, 'invalid_priority' unless CrmTask.priorities.key?(value)

    value
  end

  def task_due_at_param
    value = params[:due_at].presence
    return nil if value.nil?

    Time.zone.parse(value.to_s) || raise(InvalidParam, 'invalid_due_at')
  rescue ArgumentError
    raise InvalidParam, 'invalid_due_at'
  end

  # Valor (R$) in cents: a whole number from 0, or blank to clear it.
  def task_value_cents_param
    value = params[:value_cents]
    return nil if value.blank?

    cents = Integer(value.to_s, 10)
    raise InvalidParam, 'invalid_value' unless cents.between?(0, CrmTask::MAX_VALUE_CENTS)

    cents
  rescue ArgumentError, TypeError
    raise InvalidParam, 'invalid_value'
  end

  def task_conversation_param
    display_id = params[:conversation_display_id].presence
    return nil if display_id.nil?

    permitted_conversations.find_by(display_id: display_id) || raise(InvalidParam, 'conversation_not_found')
  end

  def permitted_conversations
    @permitted_conversations ||= Conversations::PermissionFilterService.new(
      Current.account.conversations, current_user, Current.account
    ).perform
  end
end
