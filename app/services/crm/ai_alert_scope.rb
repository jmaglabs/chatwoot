# What a person can see in the Central de alertas, in one place for the page,
# the sidebar badge and the Visão geral card.
#
#   handoffs  conversations the AI passed to people: administrators see all,
#             agents the ones in inboxes they belong to
#   cases     cases the AI opened: the conversations the person can open
#             (Conversations::PermissionFilterService)
#   budget    the limit of AI spending is near or was reached: administrators only
class Crm::AiAlertScope
  def initialize(account, user)
    @account = account
    @user = user
  end

  def handoffs
    scope = CrmAiHandoff.where(account_id: @account.id)
    return scope if administrator?

    scope.joins(:conversation).where(conversations: { inbox_id: @user.inboxes.where(account_id: @account.id).select(:id) })
  end

  def cases
    SupportCase.where(conversation_id: conversations.select(:id))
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

  def administrator?
    @user.account_users.find_by(account_id: @account.id)&.administrator?
  end
end
