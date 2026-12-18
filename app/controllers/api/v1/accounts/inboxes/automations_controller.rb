# What answers on its own in one inbox (internal AI agents or an external bot).
# destroy turns it all off for this inbox. Administrators only.
class Api::V1::Accounts::Inboxes::AutomationsController < Api::V1::Accounts::BaseController
  def destroy
    inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize inbox, :set_agent_bot?

    Inboxes::AutomationOffService.new(inbox: inbox).perform
    head :ok
  end
end
