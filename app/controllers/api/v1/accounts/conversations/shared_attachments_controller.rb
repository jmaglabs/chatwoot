# "Localização" and "Contato" of the reply box. Anyone who can reply to the
# conversation can send a location; a contact also asks to see the contacts.
class Api::V1::Accounts::Conversations::SharedAttachmentsController < Api::V1::Accounts::Conversations::BaseController
  include ReplyRuleGuard

  before_action -> { require_team_permission!('conversation_reply') }, only: [:location, :contacts]
  before_action :ensure_reply_allowed!, only: [:location, :contacts]
  rescue_from SharedAttachments::Error do |error|
    render json: { error: error.message }, status: :unprocessable_entity
  end

  def show
    render json: SharedAttachments::BaseService.status(@conversation)
  end

  def location
    @message = SharedAttachments::LocationService.new(
      **sender, params: params.permit(:latitude, :longitude, :name, :address)
    ).perform
    render 'api/v1/accounts/conversations/messages/create'
  end

  def contacts
    authorize Contact, :search?
    @messages = SharedAttachments::ContactsService.new(
      **sender, params: params.permit(:include_email, :include_company, contact_ids: [])
    ).perform
  end

  # Coordinates are read on the screen; the server only opens the short link.
  def map_link
    url = SharedAttachments::MapLink.new(params[:url]).resolve
    raise SharedAttachments::Error, I18n.t('shared_attachments.errors.map_link_invalid') if url.blank?

    render json: { url: url }
  end

  private

  def sender
    { conversation: @conversation, user: Current.user || @resource }
  end
end
