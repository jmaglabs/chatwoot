# Chatbots that answer in one inbox, chosen in the settings of the inbox. An
# inbox can have several: their triggers choose which one starts. Takes effect
# right away. Administrators only.
#
#   PATCH chatbot_ids: [...] takes the place of the chatbots linked before;
#         [] for none.
class Api::V1::Accounts::Inboxes::ChatbotsController < Api::V1::Accounts::BaseController
  include CrmChatbotErrors

  requires_account_module :chatbots
  before_action :fetch_inbox

  def show
    render_inbox
  end

  def update
    chosen = chosen_chatbots
    @inbox.with_lock do
      links.where.not(chatbot_id: chosen.map(&:id)).destroy_all
      linked = links.pluck(:chatbot_id)
      chosen.reject { |chatbot| linked.include?(chatbot.id) }.each { |chatbot| links.create!(chatbot: chatbot, inbox: @inbox) }
    end
    render_inbox
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize @inbox, :set_agent_bot?
  end

  def chosen_chatbots
    ids = params.permit(chatbot_ids: [])[:chatbot_ids]
    raise_chatbot_gone unless ids.is_a?(Array) && ids.all? { |id| id.to_s.match?(/\A\d+\z/) }

    ids = ids.map(&:to_i).uniq
    found = chatbots.where(id: ids).to_a
    raise_chatbot_gone if found.size != ids.size
    found
  end

  def raise_chatbot_gone
    @inbox.errors.add(:base, I18n.t('crm_chatbots.errors.chatbot_gone'))
    raise ActiveRecord::RecordInvalid, @inbox
  end

  def links
    CrmChatbotInbox.where(inbox_id: @inbox.id)
  end

  def chatbots
    CrmChatbot.where(account_id: Current.account.id)
  end

  def render_inbox
    render json: { payload: {
      chatbot_ids: links.order(:chatbot_id).pluck(:chatbot_id),
      chatbots: chatbots.order(:name, :id).map do |chatbot|
        chatbot.slice(:id, :name, :description, :enabled).merge(published: chatbot.published_version_id.present?)
      end
    } }
  end
end
