class Api::V1::Accounts::Conversations::SuggestionsController < Api::V1::Accounts::Conversations::BaseController
  FEATURE = 'captain_classifier'.freeze
  BLOCKED_ERRORS = { provider_missing: 'api_key_missing', disabled: 'disabled', over_budget: 'over_budget' }.freeze

  before_action :ensure_feature_enabled
  before_action :ensure_ai_available

  rescue_from Captain::ConversationClassifierService::Error do |error|
    next render_blocked(error.message.to_sym) if BLOCKED_ERRORS.key?(error.message.to_sym)

    render json: { error: error.message }, status: :unprocessable_content
  end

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

  # Without a key for the AI of this conversation, with AI off or over the monthly limit, nothing is sent to AI.
  def ensure_ai_available
    reason = Captain::ConversationClassifierService.blocked_reason(@conversation)
    render_blocked(reason) if reason
  end

  def render_blocked(reason)
    error_code = BLOCKED_ERRORS.fetch(reason)
    render json: { error: I18n.t("captain.#{error_code}"), error_code: error_code }, status: :unprocessable_content
  end

  def classifier
    Captain::ConversationClassifierService.new(conversation: @conversation)
  end
end
