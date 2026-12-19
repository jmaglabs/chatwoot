# A subject a router recognizes and the AI agent that takes care of it.
# destination_stage (optional): the card of the conversation goes to this stage
# of a funnel before the agent answers (Crm::AiAgents::RouterDestination).
class CrmAiRouterIntent < ApplicationRecord
  MAX_NAME = 80
  MAX_DESCRIPTION = 500
  MAX_EXAMPLES = 10
  MAX_EXAMPLE = 200

  belongs_to :crm_ai_router, inverse_of: :intents
  # Optional only for a readable message (agent_in_account).
  belongs_to :crm_ai_agent, optional: true
  belongs_to :destination_stage, class_name: 'CrmFunnelStage', foreign_key: :crm_funnel_stage_id, optional: true,
                                 inverse_of: false

  before_validation :normalize_texts

  validates :name, presence: { message: ->(*) { CrmAiRouter.error_text(:intent_name_blank) } },
                   length: { maximum: MAX_NAME, message: ->(*) { CrmAiRouter.error_text(:intent_name_long) } }
  validates :description, presence: { message: ->(*) { CrmAiRouter.error_text(:intent_description_blank) } },
                          length: { maximum: MAX_DESCRIPTION, message: ->(*) { CrmAiRouter.error_text(:intent_description_long) } }
  validate :agent_in_account
  validate :stage_in_account
  validate :examples_small

  private

  def normalize_texts
    self.name = name.to_s.strip
    self.description = description.to_s.strip
    self.examples = Array(examples).map { |text| text.to_s.strip }.compact_blank.uniq
  end

  def agent_in_account
    return if crm_ai_agent && crm_ai_agent.account_id == crm_ai_router&.account_id

    errors.add(:crm_ai_agent_id, CrmAiRouter.error_text(:intent_agent_invalid))
  end

  def stage_in_account
    return if crm_funnel_stage_id.nil?
    return if destination_stage && destination_stage.account_id == crm_ai_router&.account_id

    errors.add(:crm_funnel_stage_id, CrmAiRouter.error_text(:intent_stage_invalid))
  end

  def examples_small
    return if examples.size <= MAX_EXAMPLES && examples.all? { |text| text.length <= MAX_EXAMPLE }

    errors.add(:examples, CrmAiRouter.error_text(:examples_invalid))
  end
end
