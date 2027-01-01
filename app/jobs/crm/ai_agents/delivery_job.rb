# Writes one delivery with the AI of the account (Crm::AiAgents::Work: no tool,
# nothing is sent). A delivery is written once: a failed one waits for a person.
class Crm::AiAgents::DeliveryJob < ApplicationJob
  queue_as :low

  def perform(delivery_id)
    delivery = CrmAiDelivery.find_by(id: delivery_id)
    return unless delivery&.claim!
    return delivery.fail!('module_off') unless AccountModules.enabled?(delivery.account, 'ai_agents')
    return delivery.fail!('agent_gone') if delivery.agent.nil?

    write(delivery)
  end

  private

  def write(delivery)
    outcome = Crm::AiAgents::Work.new(delivery.agent).perform([{ role: 'user', content: delivery.request }])
    outcome.ok? ? delivery.deliver!(outcome.reply, outcome.cost_cents) : delivery.fail!(outcome.reason)
  rescue StandardError => e
    delivery.fail!('internal')
    ChatwootExceptionTracker.new(e, account: delivery.account).capture_exception
  end
end
