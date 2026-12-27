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
  # The provider answered without a text and without a tool call.
  EMPTY_REPLY = 'empty_reply'.freeze
  # Errors that become a failure result instead of raising.
  PROVIDER = [
    RubyLLM::Error, RubyLLM::ModelNotFoundError, RubyLLM::ConfigurationError,
    Faraday::Error, Timeout::Error, JSON::ParserError
  ].freeze

  # An account without credit comes as a rate limit from OpenAI and as a bad
  # request from Anthropic. Waiting does not solve it, so it has its own code.
  NO_CREDIT = /insufficient_quota|credit balance is too low/i

  # What the provider refused for its text: another provider is not asked to say it instead. Any other
  # failure goes to the next AI of the account, when it has one (Crm::Ai::AccountChain).
  NO_RESERVE = %w[content_filtered].freeze

  def self.code_for(error)
    return 'payment_required' if no_credit?(error)

    CODES.find { |klass, _code| error.is_a?(klass) }&.last || 'provider_error'
  end

  # Codes of a provider that refuses the account, not one call: a wrong key or no credit.
  REFUSED = %w[unauthorized payment_required].freeze

  # The next call would be refused too. A 403 does not count: it may be about the text of
  # one conversation (a content filter of OpenRouter, for example).
  def self.refused?(error)
    !error.is_a?(RubyLLM::ForbiddenError) && REFUSED.include?(code_for(error))
  end

  # For the log: the error class and, from OpenAI, the code and the parameter it
  # refused. Never the message, which may repeat what was sent.
  def self.log_detail(error)
    body = error.response&.body if error.is_a?(RubyLLM::Error)
    body = JSON.parse(body) if body.is_a?(String)
    details = body.is_a?(Hash) && body['error'].is_a?(Hash) ? body['error'].values_at('code', 'param') : []
    [error.class, *details.grep(/\A[\w.\[\]]{1,80}\z/)].join(' ')
  rescue JSON::ParserError
    error.class.to_s
  end

  def self.no_credit?(error)
    return false unless error.is_a?(RubyLLM::Error)

    body = error.response&.body
    NO_CREDIT.match?("#{error.message} #{body.is_a?(String) ? body : body.to_json}")
  end
end
