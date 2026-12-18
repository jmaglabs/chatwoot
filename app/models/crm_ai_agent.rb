# An AI agent of the account: answers customers in the inboxes it is linked
# to, using its instructions and knowledge text, and hands the conversation to
# a human when it cannot help. An agent acts where it is linked while it is
# turned on (`enabled`); turned off, it keeps its links and answers nowhere.
#
# The columns are the published configuration. Changes may wait in `draft`, and
# every published change is kept in `versions` (see Crm::AiAgents::Versions).
#
# An inbox can have several agents: at most one triage agent, which answers
# first and passes the conversation to one of its route targets (for example
# a finance specialist), and any number of specialists. A route target acts
# in a conversation once an agent passes it, even when it is not linked to
# that inbox itself. Every call goes through Crm::Ai::Client (monthly budget
# and the account's own key), with the provider and model of the agent. There is
# no default: when the account has no key of that provider, the agent is blocked
# and the conversation goes to a person.
class CrmAiAgent < ApplicationRecord
  ROLES = %w[triage specialist].freeze
  MAX_ROUTING_DESCRIPTION = 500
  # handoff is always on; the others are chosen per agent and start off
  # (see Crm::AiAgents::Actions).
  CAPABILITIES = %w[handoff move_card open_case schedule_followup].freeze
  ACTIVE_CAPABILITIES = CAPABILITIES
  MAX_INSTRUCTIONS = 8_000
  MAX_KNOWLEDGE = 30_000
  MAX_HANDOFF_MESSAGE = 1_000
  BOT_MARKER = 'crm_ai_agent'.freeze
  # Which linked agent answers first in an inbox: its triage agent, else the oldest.
  ENTRY_ORDER = Arel.sql("CASE WHEN crm_ai_agents.role = 'triage' THEN 0 ELSE 1 END").freeze

  belongs_to :account
  belongs_to :agent_bot, optional: true
  belongs_to :handoff_team, class_name: 'Team', optional: true
  belongs_to :handoff_assignee, class_name: 'User', optional: true
  has_many :crm_ai_agent_inboxes, dependent: :destroy
  has_many :inboxes, through: :crm_ai_agent_inboxes
  has_many :handoffs, class_name: 'CrmAiHandoff', dependent: :nullify
  has_many :routes, class_name: 'CrmAiAgentRoute', dependent: :destroy, inverse_of: :crm_ai_agent
  has_many :route_targets, through: :routes, source: :target_agent
  has_many :incoming_routes, class_name: 'CrmAiAgentRoute', foreign_key: :target_agent_id, dependent: :destroy,
                             inverse_of: :target_agent
  has_many :conversation_agents, class_name: 'CrmAiConversationAgent', dependent: :destroy
  has_many :versions, class_name: 'CrmAiAgentVersion', dependent: :delete_all
  # Who saved the draft: a person or an external AI (one of them).
  belongs_to :draft_saved_by, class_name: 'User', optional: true
  belongs_to :draft_mcp_access, class_name: 'CrmAiMcpAccess', optional: true

  validates :name, presence: { message: ->(*) { error_text(:name_blank) } }, length: { maximum: 80, message: ->(*) { error_text(:name_long) } }
  validates :instructions, length: { maximum: MAX_INSTRUCTIONS, message: ->(*) { error_text(:instructions_long) } }
  validates :knowledge, length: { maximum: MAX_KNOWLEDGE, message: ->(*) { error_text(:knowledge_long) } }
  validates :handoff_message, length: { maximum: MAX_HANDOFF_MESSAGE, message: ->(*) { error_text(:handoff_message_long) } }
  validates :role, inclusion: { in: ROLES, message: ->(*) { error_text(:role_invalid) } }
  validates :routing_description, length: { maximum: MAX_ROUTING_DESCRIPTION, message: ->(*) { error_text(:routing_description_long) } }
  validates :max_replies_per_conversation,
            numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 200, message: ->(*) { error_text(:reply_limit_invalid) } }
  # Only checked when chosen: an agent whose key was removed can still be edited.
  validate :provider_choice_usable, if: -> { new_record? || will_save_change_to_provider? || will_save_change_to_model? }
  validate :capabilities_known
  # Checked when chosen: an agent that names a person who left can still be turned off.
  validate :handoff_team_in_account, if: :will_save_change_to_handoff_team_id?
  validate :handoff_assignee_in_account, if: :will_save_change_to_handoff_assignee_id?
  validate :one_triage_per_inbox, if: -> { triage? && persisted? && will_save_change_to_role? }

  before_validation :normalize_capabilities
  before_validation :normalize_provider_choice
  before_save :sync_agent_bot
  after_update_commit -> { Crm::AiAgents::TurnedOffJob.perform_later(self) }, if: -> { saved_change_to_enabled? && !enabled? }

  # Agents turned on and linked to this inbox, triage first.
  def self.answering_in(inbox)
    joins(:crm_ai_agent_inboxes).where(enabled: true, crm_ai_agent_inboxes: { inbox_id: inbox.id }, account_id: inbox.account_id)
                                .order(ENTRY_ORDER, :id)
  end

  # The agent that answers first in this inbox (its triage agent, else the
  # oldest one), or nil when no agent that is on is linked or the inbox uses an
  # external bot (links made before the exclusive mode are ignored).
  def self.active_for(inbox)
    return if inbox.nil? || inbox.external_bot_active?

    answering_in(inbox).first
  end

  # The agent that answers in this conversation now: the one it was passed to,
  # while that agent can still be reached from the inbox, else the entry agent.
  def self.for_conversation(conversation)
    entry = active_for(conversation.inbox)
    return if entry.nil?

    current = CrmAiConversationAgent.find_by(conversation_id: conversation.id)&.crm_ai_agent
    current && reachable_ids(conversation.inbox).include?(current.id) ? current : entry
  end

  # Ids of the agents that answer in the inbox and of every agent they can pass to.
  def self.reachable_ids(inbox)
    with_targets(answering_in(inbox).pluck(:id))
  end

  # The given agents and every agent they can pass to, directly or not. An
  # agent turned off receives nothing and passes nothing on.
  def self.with_targets(ids)
    found = ids
    frontier = found
    while frontier.any?
      frontier = CrmAiAgentRoute.joins(:target_agent).where(crm_ai_agents: { enabled: true }, crm_ai_agent_id: frontier)
                                .where.not(target_agent_id: found).distinct.pluck(:target_agent_id)
      found += frontier
    end
    found
  end

  def self.error_text(key)
    I18n.t("crm_ai_agents.errors.#{key}")
  end

  def triage?
    role == 'triage'
  end

  def capability?(name)
    capabilities.include?(name.to_s) && ACTIVE_CAPABILITIES.include?(name.to_s)
  end

  private

  def normalize_capabilities
    self.capabilities = (Array(capabilities).map(&:to_s) | ['handoff']).uniq
    self.role = role.to_s.strip.presence || 'specialist'
    self.routing_description = routing_description.to_s.strip.presence
  end

  def normalize_provider_choice
    self.provider = provider.to_s.strip.downcase.presence
    self.model = model.to_s.strip.presence
  end

  def provider_choice_usable
    Crm::Ai::ProviderChoice.new(account, provider, model).errors.each do |attribute, code|
      errors.add(attribute, self.class.error_text(code))
    end
  end

  def one_triage_per_inbox
    taken = CrmAiAgentInbox.joins(:crm_ai_agent).where(inbox_id: crm_ai_agent_inboxes.select(:inbox_id))
                           .where(crm_ai_agents: { role: 'triage' }).where.not(crm_ai_agent_id: id).exists?
    errors.add(:role, self.class.error_text(:triage_taken)) if taken
  end

  def capabilities_known
    unknown = capabilities - CAPABILITIES
    errors.add(:capabilities, self.class.error_text(:capability_invalid)) if unknown.any?
  end

  def handoff_team_in_account
    return if handoff_team_id.blank? || Team.exists?(id: handoff_team_id, account_id: account_id)

    errors.add(:handoff_team_id, self.class.error_text(:team_invalid))
  end

  def handoff_assignee_in_account
    return if handoff_assignee_id.blank? || AccountUser.exists?(user_id: handoff_assignee_id, account_id: account_id)

    errors.add(:handoff_assignee_id, self.class.error_text(:assignee_invalid))
  end

  # Messages go out from a hidden bot of the account named after the agent,
  # so they show the agent name and never count as a human reply.
  def sync_agent_bot
    bot = agent_bot || AgentBot.new(account: account, bot_config: { BOT_MARKER => true })
    bot.name = name
    bot.description = 'AI agent'
    bot.save! if bot.new_record? || bot.changed?
    self.agent_bot = bot
  end
end
