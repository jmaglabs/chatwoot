# Published versions of a chatbot. Restoring one brings it back as the draft,
# to look at and publish. Administrators only.
class Api::V1::Accounts::Crm::ChatbotVersionsController < Api::V1::Accounts::Crm::BaseController
  include CrmChatbotErrors

  requires_account_module :chatbots
  before_action :fetch_chatbot

  def index
    @versions = @chatbot.versions.includes(:user).select(:id, :chatbot_id, :number, :user_id, :created_at).newest_first
  end

  def show
    @version = @chatbot.versions.find(params[:id])
  end

  def restore
    Crm::Chatbots::Versions.new(@chatbot, user: Current.user).restore!(@chatbot.versions.find(params[:id]))
    render 'api/v1/accounts/crm/chatbots/show'
  end

  private

  def fetch_chatbot
    authorize CrmChatbot, :update?
    @chatbot = CrmChatbot.where(account_id: Current.account.id).find(params[:chatbot_id])
  end
end
