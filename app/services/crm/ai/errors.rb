# Maps provider and network errors raised during a CRM AI call to the short
# codes saved on CrmAiUsage#error_code and returned in Crm::Ai::Result.
module Crm::Ai::Errors
  CODES = [
    [RubyLLM::RateLimitError, 'rate_limited'],
    [RubyLLM::UnauthorizedError, 'unauthorized'],
    [RubyLLM::ForbiddenError, 'unauthorized'],
    [RubyLLM::PaymentRequiredError, 'payment_required'],
    [RubyLLM::ContextLengthExceededError, 'context_too_long'],
    [RubyLLM::ContentFilterError, 'content_filtered'],
    [RubyLLM::OverloadedError, 'provider_unavailable'],
    [RubyLLM::ServiceUnavailableError, 'provider_unavailable'],
    [RubyLLM::ServerError, 'provider_unavailable'],
    [RubyLLM::BadRequestError, 'bad_request'],
    [RubyLLM::ModelNotFoundError, 'model_not_found'],
    [RubyLLM::ConfigurationError, 'configuration'],
    [Faraday::TimeoutError, 'timeout'],
    [Timeout::Error, 'timeout'],
    [Faraday::ConnectionFailed, 'connection_failed']
  ].freeze
  # Errors that become a failure result instead of raising.
  PROVIDER = [
    RubyLLM::Error, RubyLLM::ModelNotFoundError, RubyLLM::ConfigurationError,
    Faraday::Error, Timeout::Error, JSON::ParserError
  ].freeze

  def self.code_for(error)
    CODES.find { |klass, _code| error.is_a?(klass) }&.last || 'provider_error'
  end
end
