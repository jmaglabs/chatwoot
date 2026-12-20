# Rings the team about a case: a new one (support_case_opened) or one that waits
# for the team without news (support_case_stale). Each person gets it in the
# bell of the Caixa de Entrada, and by e-mail and push as they chose in Perfil >
# Notificações. Nothing goes to the customer.
class Crm::SupportCases::NotifyTeamJob < ApplicationJob
  queue_as :default

  TYPES = [Crm::SupportCases::NOTIFY_OPENED, Crm::SupportCases::NOTIFY_STALE].freeze

  def perform(support_case_id, notification_type)
    support_case = SupportCase.find_by(id: support_case_id)
    return if support_case.nil? || support_case.resolved_at? || TYPES.exclude?(notification_type)
    return unless AccountModules.enabled?(support_case.conversation.account, 'support_cases')

    self.class.notify(support_case, notification_type)
  end

  # How many people were notified.
  def self.notify(support_case, notification_type)
    support_case.team_to_notify.count do |user|
      NotificationBuilder.new(notification_type: notification_type, user: user, account: support_case.conversation.account,
                              primary_actor: support_case.conversation, secondary_actor: support_case).perform.present?
    end
  end
end
