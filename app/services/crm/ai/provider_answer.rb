# Reads what the provider answered: text, tool calls and tokens. Part of Crm::Ai::Client.
module Crm::Ai::ProviderAnswer
  private

  def token_counts(llm, response)
    tokens = safe_tokens(llm)
    tokens = safe_tokens(response) if tokens.nil? || (tokens.input.nil? && tokens.output.nil?)
    [tokens&.input.to_i, tokens&.output.to_i]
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
end
