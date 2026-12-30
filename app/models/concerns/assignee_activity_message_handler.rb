module AssigneeActivityMessageHandler
  extend ActiveSupport::Concern

  private

  # Activity notes are shared by every agent of the account and are often
  # written by jobs (auto-assignment, automations) that run in English:
  # write them in the account language, as "Atribuído a … por Política Padrão".
  def with_account_locale(&)
    locale = account&.locale.presence
    locale = I18n.default_locale unless locale && I18n.available_locales.map(&:to_s).include?(locale.to_s)
    I18n.with_locale(locale, &)
  end

  def create_assignee_change_activity(user_name)
    user_name = activity_message_owner(user_name)

    return unless user_name

    content = generate_assignee_change_activity_content(user_name)
    ::Conversations::ActivityMessageJob.perform_later(self, activity_message_params(content)) if content
  end

  def generate_assignee_change_activity_content(user_name)
    return takeover_activity_content(user_name) if @attendance_takeover

    params = { assignee_name: assignee&.name || '', user_name: user_name }
    key = assignee_id ? 'assigned' : 'removed'
    key = 'self_assigned' if self_assign? assignee_id
    I18n.t("conversations.activity.assignee.#{key}", **params)
  end

  # Taken from a colleague (Conversations::AttendanceRecorder): after the idle time, or by an administrator.
  def takeover_activity_content(user_name)
    key = @attendance_takeover[:minutes] ? 'idle_takeover' : 'taken_over'
    I18n.t("conversations.activity.assignee.#{key}", user_name: user_name, **@attendance_takeover)
  end

  def activity_message_owner(user_name)
    if !user_name && Current.executed_by.present?
      user_name = case Current.executed_by
                  when AssignmentPolicy
                    I18n.t('auto_assignment.policy_actor', policy_name: Current.executed_by.name)
                  when Inbox
                    I18n.t('auto_assignment.default_policy_name')
                  else
                    I18n.t('automation.system_name')
                  end
    end
    user_name
  end
end
