# Sorts one made-up sentence with a router, saved or still on the screen, and
# says which agent would answer. The call is real (feature 'test', credits of the
# account), but nothing is sent nor written.
class Crm::AiAgents::RouterTest
  MAX_CHARS = 2_000

  def initialize(router, text)
    @router = router
    @text = text.to_s.strip.truncate(MAX_CHARS)
  end

  def perform
    result = Crm::AiAgents::RouterClassifier.new(@router, feature: 'test').call([{ role: 'user', content: @text }])
    reason = reason_for(result)
    agent = reason == 'chosen' ? result.intent.crm_ai_agent : fallback
    { intent: result.intent&.name, confidence: result.confidence, min_confidence: @router.min_confidence, reason: reason,
      agent_id: agent&.id, agent_name: agent&.name, stage_name: (stage_name(result.intent) if reason == 'chosen'),
      error: result.error, **cost(result.usage) }
  end

  private

  def reason_for(result)
    return 'failed' if result.error
    return 'no_intent' if result.intent.nil?
    return 'low_confidence' if result.confidence < @router.min_confidence

    result.intent.crm_ai_agent.enabled? ? 'chosen' : 'agent_off'
  end

  def stage_name(intent)
    stage = intent.destination_stage
    stage && "#{stage.funnel.name} › #{stage.name}"
  end

  # As CrmAiRouter#entry_agent, also for a router that is off.
  def fallback
    @router.agents.first
  end

  def cost(usage)
    { model: usage&.model, input_tokens: usage&.input_tokens.to_i, output_tokens: usage&.output_tokens.to_i,
      cost_cents: usage&.cost_cents.to_f, latency_ms: usage&.latency_ms }
  end
end
