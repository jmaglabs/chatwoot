class Api::V1::Accounts::Conversations::MessagesController < Api::V1::Accounts::Conversations::BaseController
  before_action :ensure_api_inbox, only: :update
  before_action -> { require_team_permission!('conversation_reply') }, only: [:create, :destroy, :retry], unless: :private_note?
  before_action :ensure_reply_allowed!, only: :create, if: :reply_to_customer?

  def index
    @messages = message_finder.perform
  end

  def create
    user = Current.user || @resource
    mb = Messages::MessageBuilder.new(user, @conversation, params)
    @message = mb.perform
  rescue StandardError => e
    render_could_not_create_error(e.message)
  end

  def update
    Messages::StatusUpdateService.new(message, permitted_params[:status], permitted_params[:external_error]).perform
    @message = message
  end

  def destroy
    ActiveRecord::Base.transaction do
      # keeps the forward marker so replies to a deleted forward stay out of this conversation
      message.update!(content: I18n.t('conversations.messages.deleted'), content_type: :text,
                      content_attributes: message.content_attributes.slice('forwarded_message_id').merge(deleted: true))
      message.attachments.destroy_all
    end
  end

  def retry
    return if message.blank?

    ::SendReplyJob.perform_later(message.id) if claim_message_retry
  rescue StandardError => e
    render_could_not_create_error(e.message)
  end

  def translate
    return head :ok if already_translated_content_available?

    translated_content = translate_message

    if translated_content.present?
      translations = {}
      translations[permitted_params[:target_language]] = translated_content
      translations = message.translations.merge!(translations) if message.translations.present?
      message.update!(translations: translations, translation_provider: translation_provider)
    end

    render json: { content: translated_content }
  rescue Integrations::GoogleTranslate::Client::InvalidCredentials => e
    render_could_not_create_error(e.message)
  rescue Google::Cloud::Error => e
    # `details` carries the clean human message; `message` includes gRPC debug noise
    render_could_not_create_error(e.details.presence || e.message)
  end

  private

  # "Só o atribuído responde" (Conversations::ReplyRule): only the people the
  # conversation is assigned to answer the customer. The access token of an
  # administrator (integrations such as n8n) is not held to it.
  def ensure_reply_allowed!
    return if admin_access_token?

    rule = Conversations::ReplyRule.new(conversation: @conversation, user: Current.user)
    refusal = rule.refusal
    return if refusal.nil?

    render json: { error: I18n.t("conversations.reply_rule.#{refusal}", name: @conversation.assignee&.name.to_s), reason: refusal },
           status: :forbidden
  end

  # A public answer: an incoming message (API inboxes) is the customer's, and
  # a type the builder does not know is refused by it.
  def reply_to_customer?
    !private_note? && ['', 'outgoing', 'template'].include?(params[:message_type].to_s)
  end

  def admin_access_token?
    authenticate_by_access_token? && Current.account_user&.administrator?
  end

  # Notes stay inside the team: who does not answer the customer can still write them.
  def private_note?
    return ActiveModel::Type::Boolean.new.cast(params[:private]) if action_name == 'create'

    @conversation.messages.find_by(id: permitted_params[:id])&.private? || false
  end

  def translation_provider
    'google_translate'
  end

  def translate_message
    hook = Current.account.hooks.find_by(app_id: 'google_translate')
    Integrations::GoogleTranslate::ProcessorService.new(hook: hook).translate_message(message, permitted_params[:target_language]) if hook
  end

  def message
    @message ||= @conversation.messages.find(permitted_params[:id])
  end

  def message_finder
    @message_finder ||= MessageFinder.new(@conversation, params)
  end

  def claim_message_retry
    message.with_lock do
      next false unless message.failed?

      Messages::StatusUpdateService.new(message, 'sent').perform
      clear_source_id unless @conversation.inbox.api? || @conversation.inbox.web_widget?
      true
    end
  end

  def clear_source_id
    Rails.logger.info "Cleared older source ID #{message.source_id} for message #{message.id}" if message.source_id.present?
    message.update!(source_id: nil)
  end

  def permitted_params
    params.permit(:id, :target_language, :status, :external_error)
  end

  def already_translated_content_available?
    message.translations.present? && message.translations[permitted_params[:target_language]].present?
  end

  # API inbox check
  def ensure_api_inbox
    # Only API inboxes can update messages
    render json: { error: 'Message status update is only allowed for API inboxes' }, status: :forbidden unless @conversation.inbox.api?
  end
end
