# Asks the reserves of the account when the AI chosen fails (Crm::Ai::AccountChain). Part of
# Crm::Ai::Client, which sets @tool_ran after each attempt.
module Crm::Ai::Reserves
  private

  # Runs one attempt for each AI that may answer, until one does. When all of them fail, the first
  # failure that may pass (busy, out of the air) is the one that counts: the result is only refused
  # when every key was.
  def with_reserves(candidates)
    chosen = provider
    failures = []
    (candidates.presence || [chosen]).each do |candidate|
      @provider = candidate
      result = yield
      candidate.remember(result)
      return result unless next_may_answer?(result)

      failures << result
    end
    failures.find { |failure| !failure.refused? } || failures.first
  ensure
    @provider = chosen
  end

  def next_may_answer?(result)
    result.error? && !@tool_ran && Crm::Ai::Errors::NO_RESERVE.exclude?(result.error_code)
  end

  # The AI chosen, then the reserves; one that cannot see is not asked about photos.
  def candidates_for(request)
    return [provider] unless @reserves

    photos = request[:history].any? { |message| message[:images].any? }
    chain.candidates(provider) { |item| item.equal?(provider) || !photos || item.options.sees_images? != false }
  end

  def chain
    @chain ||= Crm::Ai::AccountChain.new(account, settings: settings)
  end
end
