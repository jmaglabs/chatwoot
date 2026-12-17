class Api::V1::Accounts::Conversations::SuggestionsController < Api::V1::Accounts::Conversations::BaseController
  FEATURE = 'captain_classifier'.freeze

  before_action :ensure_feature_enabled
  before_action :ensure_ai_key

  def labels
    render json: { labels: classifier.labels }
  end

  def priority
    render json: classifier.priority
  end

  private

  def ensure_feature_enabled
    raise Pundit::NotAuthorizedError unless Current.account.feature_enabled?(FEATURE)
  end

  # Without the account's OpenRouter key nothing is sent to AI.
  def ensure_ai_key
    return if Captain::JevClient.configured?(Current.account.id)

    render json: { error: I18n.t('captain.api_key_missing'), error_code: 'api_key_missing' }, status: :unprocessable_content
  end

  def classifier
    Captain::ConversationClassifierService.new(conversation: @conversation)
  end
end
