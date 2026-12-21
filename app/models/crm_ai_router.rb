# Chooses which AI agent answers each customer message. It is not an agent and
# never writes to the customer: it reads the message, finds its subject (one of
# its intents) and how sure it is. In doubt the conversation stays with the agent
# that has it or goes to the fallback agent, who asks the customer.
#
# An inbox is answered by one agent or by one router. The conversation keeps its
# agent and only moves with another intent and min_confidence (%). The call uses
# the provider and model of the router, in the monthly budget of the account,
# with context_messages previous messages. switch_message, when there is one, is
# sent to the customer as it is when the agent changes.
#
# See Crm::AiAgents::RouterTurn.
# == Schema Information
#
# Table name: crm_ai_routers
#
#  id                :bigint           not null, primary key
#  context_messages  :integer          default(8), not null
#  enabled           :boolean          default(FALSE), not null
#  min_confidence    :integer          default(60), not null
#  model             :string(120)
#  name              :string(80)       not null
#  provider          :string(20)
#  switch_message    :text
#  created_at        :datetime         not null
#  updated_at        :datetime         not null
#  account_id        :bigint           not null
#  fallback_agent_id :bigint
#
# Indexes
#
#  index_crm_ai_routers_on_account_id         (account_id)
#  index_crm_ai_routers_on_fallback_agent_id  (fallback_agent_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (fallback_agent_id => crm_ai_agents.id) ON DELETE => nullify
#
class CrmAiRouter < ApplicationRecord
  MAX_NAME = 80
  MAX_INTENTS = 20
  MAX_CONTEXT = 16
  MAX_SWITCH_MESSAGE = 1_000

  belongs_to :account
  belongs_to :fallback_agent, class_name: 'CrmAiAgent', optional: true
  has_many :intents, -> { order(:position, :id) }, class_name: 'CrmAiRouterIntent', dependent: :destroy, inverse_of: :crm_ai_router,
                                                   autosave: true
  has_many :crm_ai_router_inboxes, dependent: :destroy
  has_many :inboxes, through: :crm_ai_router_inboxes

  validates :name, presence: { message: ->(*) { error_text(:name_blank) } },
                   length: { maximum: MAX_NAME, message: ->(*) { error_text(:name_long) } }
  validates :min_confidence, numericality: { only_integer: true, in: 0..100, message: ->(*) { error_text(:min_confidence_invalid) } }
  validates :context_messages, numericality: { only_integer: true, in: 0..MAX_CONTEXT, message: ->(*) { error_text(:context_messages_invalid) } }
  validates :switch_message, length: { maximum: MAX_SWITCH_MESSAGE, message: ->(*) { error_text(:switch_message_long) } }
  # As in the agents: one whose key was removed can still be edited.
  validate :provider_choice_usable, if: -> { new_record? || will_save_change_to_provider? || will_save_change_to_model? }
  validate :fallback_in_account
  validate :intents_usable
  validate :ready_to_turn_on, if: -> { enabled? && who_answers_changed? }

  before_validation :normalize_texts

  def self.for_inbox(inbox)
    joins(:crm_ai_router_inboxes).find_by(crm_ai_router_inboxes: { inbox_id: inbox.id }, account_id: inbox.account_id)
  end

  def self.error_text(key)
    I18n.t("crm_ai_routers.errors.#{key}")
  end

  # Who answers while there is no choice yet, or in doubt: the fallback agent, else
  # (it was turned off or deleted) the first agent of the list that is on.
  def entry_agent
    agents.first if enabled?
  end

  # Agents turned on that it can send a conversation to.
  def agents
    [fallback_agent, *intents.map(&:crm_ai_agent)].compact.select(&:enabled?).uniq
  end

  # After a change nobody may answer there any more: what waits goes to the team.
  def release_inboxes
    inboxes.each(&:release_bot_conversations_later)
  end

  private

  def normalize_texts
    self.name = name.to_s.strip
    self.provider = provider.to_s.strip.downcase.presence
    self.model = model.to_s.strip.presence
    self.switch_message = switch_message.to_s.strip.presence
  end

  def kept_intents
    intents.reject(&:marked_for_destruction?)
  end

  def provider_choice_usable
    Crm::Ai::ProviderChoice.new(account, provider, model).errors.each do |attribute, code|
      errors.add(attribute, self.class.error_text(code))
    end
  end

  def fallback_in_account
    return if fallback_agent_id.nil? || (fallback_agent && fallback_agent.account_id == account_id)

    errors.add(:fallback_agent_id, self.class.error_text(:fallback_invalid))
  end

  def intents_usable
    names = kept_intents.map { |intent| intent.name.to_s.strip.downcase }
    errors.add(:intents, self.class.error_text(:intents_many)) if names.size > MAX_INTENTS
    errors.add(:intents, self.class.error_text(:intent_repeated)) if names.compact_blank.uniq.size < names.compact_blank.size
  end

  def who_answers_changed?
    will_save_change_to_enabled? || will_save_change_to_fallback_agent_id? || intents.any?(&:changed_for_autosave?)
  end

  # On and empty it would hold the inbox and nobody would answer.
  def ready_to_turn_on
    errors.add(:intents, self.class.error_text(:intents_blank)) if kept_intents.empty?
    errors.add(:fallback_agent_id, self.class.error_text(:fallback_blank)) if fallback_agent_id.nil?
  end
end
