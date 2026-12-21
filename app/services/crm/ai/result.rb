# Outcome of one Crm::Ai::Client call. Never raises; check ok?/blocked?.
#   content        - reply text (nil unless ok)
#   tool_calls     - [{ id:, name:, arguments: }] the model requested during the call
#   blocked_reason - :disabled, :over_budget, :provider_missing or :contact_ai_blocked (then usage is nil)
#   error_code     - short provider error code (see Crm::Ai::Errors::CODES)
#   usage          - the CrmAiUsage row recorded for the call
class Crm::Ai::Result
  attr_reader :content, :tool_calls, :blocked_reason, :error_code, :usage

  def self.success(content:, usage:, tool_calls: [])
    new(status: :ok, content: content, tool_calls: tool_calls, usage: usage)
  end

  def self.blocked(reason, usage:)
    new(status: :blocked, blocked_reason: reason, usage: usage)
  end

  def self.failure(error_code, usage:)
    new(status: :error, error_code: error_code, usage: usage)
  end

  # details: content:, tool_calls:, blocked_reason:, error_code:
  def initialize(status:, usage: nil, **details)
    @status = status
    @usage = usage
    @content = details[:content]
    @tool_calls = details.fetch(:tool_calls, [])
    @blocked_reason = details[:blocked_reason]
    @error_code = details[:error_code]
  end

  def ok?
    @status == :ok
  end

  def blocked?
    @status == :blocked
  end

  # Blocked for every call of the account (AI off, budget), not only for a provider without a key.
  def account_blocked?
    blocked? && blocked_reason != :provider_missing
  end

  # Why there is no answer, or nil.
  def problem
    (blocked_reason || error_code)&.to_s
  end

  def error?
    @status == :error
  end
end
