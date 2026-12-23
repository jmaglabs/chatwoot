# Readable 422 for the screens of the AI agents.
module CrmAiAgentErrors
  extend ActiveSupport::Concern

  included do
    rescue_from ActiveRecord::RecordInvalid, with: :render_agent_invalid
  end

  private

  # rescue_from runs after the around_action that sets the language has ended,
  # and the messages are only built when read, so they are read again in the
  # language of the person (or of the account).
  def render_agent_invalid(exception)
    errors = exception.record.errors
    set_locale(locale_from_user || locale_from_account(@current_account)) do
      render json: { message: errors.map(&:message).uniq.join(' '), attributes: errors.attribute_names }, status: :unprocessable_entity
    end
  end
end
