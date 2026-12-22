# Automations: administrators and the roles with automation_manage (a role holds it only
# with conversation_manage, CustomRole::NEEDS: a rule runs on every conversation).
# A rule does not do for the person what their role does not let them do, and sending
# conversations to other systems (webhooks) stays with administrators.
class AutomationRulePolicy < ApplicationPolicy
  ACTION_PERMISSIONS = Macro::ACTION_PERMISSIONS.merge(
    'conversation_reply' => [*Macro::ACTION_PERMISSIONS['conversation_reply'], 'send_whatsapp_template'],
    'conversation_update' => [*Macro::ACTION_PERMISSIONS['conversation_update'], 'open_conversation', 'pending_conversation']
  ).freeze
  ADMINISTRATOR_ACTIONS = %w[send_webhook_event].freeze

  def index?
    manager?
  end

  def create?
    manager?
  end

  def show?
    manager?
  end

  def update?
    manager?
  end

  def clone?
    manager?
  end

  def destroy?
    manager?
  end

  def allows_actions?(actions)
    return true if @account_user.administrator?

    names = Array(actions).pluck('action_name').map(&:to_s)
    return false if names.intersect?(ADMINISTRATOR_ACTIONS)

    ACTION_PERMISSIONS.all? { |permission, needed_by| !names.intersect?(needed_by) || @account_user.allowed?(permission) }
  end

  private

  def manager?
    @account_user.allowed?('automation_manage')
  end
end
