# Error answers of the chatbot screens: `message` to show and, when the flow is
# not ready, `problems` with the block of each one.
module CrmChatbotErrors
  extend ActiveSupport::Concern

  included do
    rescue_from ActiveRecord::RecordInvalid, with: :render_chatbot_invalid
    rescue_from Crm::Chatbots::Versions::Invalid, with: :render_flow_invalid
  end

  private

  # rescue_from runs outside the locale of the request, and the messages of
  # the record are only written here: without this they come in English.
  def render_chatbot_invalid(error)
    switch_locale_using_account_locale do
      errors = error.record.errors
      render json: { message: errors.map(&:message).uniq.join(' '), attributes: errors.attribute_names,
                     field_errors: errors.to_hash.transform_values(&:uniq) }, status: :unprocessable_entity
    end
  end

  def render_flow_invalid(error)
    render json: { message: error.message, problems: error.problems }, status: :unprocessable_entity
  end
end
