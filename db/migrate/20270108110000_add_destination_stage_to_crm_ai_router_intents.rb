# Optional destination of an intent: the card of the conversation goes to this
# stage (and so to its funnel) before the agent answers. A deleted stage only
# clears the destination.
class AddDestinationStageToCrmAiRouterIntents < ActiveRecord::Migration[7.1]
  def change
    add_reference :crm_ai_router_intents, :crm_funnel_stage, null: true,
                                                             foreign_key: { on_delete: :nullify }
  end
end
