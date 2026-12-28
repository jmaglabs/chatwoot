# What a person can see in Atendimento, in one place for the page,
# the sidebar badge and the Visão geral card.
#
#   handoffs  conversations the AI passed to people: administrators see all,
#             agents the ones they can open
#   cases     cases the AI opened: the conversations the person can open
#             (Conversations::PermissionFilterService)
#   attendance_handoffs, attendance_cases  the same, without the emails: what
#             Atendimento shows and counts (emails live in the Webmail)
#   budget    the limit of AI spending is near or was reached: administrators only
class Crm::AiAlertScope
  def initialize(account, user)
    @account = account
    @user = user
  end

  def handoffs
    scope = CrmAiHandoff.where(account_id: @account.id)
    return scope if administrator?

    scope.where(conversation_id: conversations.select(:id))
  end

  def cases
    SupportCase.where(conversation_id: conversations.select(:id))
  end

  def attendance_handoffs
    without_email(handoffs)
  end

  def attendance_cases
    without_email(cases)
  end

  # Only the ones still to be seen.
  def budget
    return CrmAiBudgetAlert.none unless administrator?

    CrmAiBudgetAlert.where(account_id: @account.id).alerts(Crm::Ai::Budget.current_month(@account))
  end

  def conversations
    @conversations ||= Conversations::PermissionFilterService.new(@account.conversations, @user, @account).perform
  end

  private

  def without_email(alerts)
    alerts.where.not(conversation_id: Conversations::ChannelRule.email(@account.conversations, @account).select(:id))
  end

  def administrator?
    @user.account_users.find_by(account_id: @account.id)&.administrator?
  end
end
