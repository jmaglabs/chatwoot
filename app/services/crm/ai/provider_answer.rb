# Reads what the provider answered: text, tool calls, tokens and time. Part of Crm::Ai::Client.
module Crm::Ai::ProviderAnswer
  private

  # [input, output, read from the cache, written to the cache]. RubyLLM leaves the cached
  # tokens out of input; here input is everything that was sent, as the provider charges it.
  def token_counts(llm, response)
    tokens = safe_tokens(llm)
    tokens = safe_tokens(response) if tokens.nil? || (tokens.input.nil? && tokens.output.nil?)
    read = tokens&.cache_read.to_i
    written = tokens&.cache_write.to_i
    [tokens&.input.to_i + read + written, tokens&.output.to_i, read, written]
  end

  def safe_tokens(object)
    object.tokens if object.respond_to?(:tokens)
  rescue StandardError
    nil
  end

  def text_of(response)
    content = response&.content
    content = content.text if content.respond_to?(:text)
    content&.to_s
  end

  def tool_calls_since(llm, index)
    llm.messages.drop(index).select(&:tool_call?).flat_map do |message|
      message.tool_calls.values.map { |call| { id: call.id, name: call.name, arguments: call.arguments } }
    end
  end

  def monotonic_now
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  def elapsed_ms(started)
    ((monotonic_now - started) * 1000).round
  end
end
