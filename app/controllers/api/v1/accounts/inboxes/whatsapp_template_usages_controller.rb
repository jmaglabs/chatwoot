# Times each template of the inbox was sent by a person of the account, for the order of the template picker.
# Whoever sees the inbox can read it. Only name, language and counts leave.
class Api::V1::Accounts::Inboxes::WhatsappTemplateUsagesController < Api::V1::Accounts::BaseController
  before_action :fetch_inbox

  def show
    render json: { payload: Whatsapp::Templates::UsageCounter.new(inbox: @inbox).perform }
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize @inbox, :show?
  end
end
