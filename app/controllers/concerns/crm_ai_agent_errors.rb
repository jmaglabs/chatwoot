# Readable 422 for the screens of the AI agents.
module CrmAiAgentErrors
  extend ActiveSupport::Concern

  included do
    rescue_from ActiveRecord::RecordInvalid, with: :render_agent_invalid
  end

  private

  def render_agent_invalid(exception)
    errors = exception.record.errors
    render json: { message: errors.map(&:message).uniq.join(' '), attributes: errors.attribute_names }, status: :unprocessable_entity
  end
end
