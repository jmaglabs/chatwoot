# An AI agent of the account: answers customers in the inboxes it is linked
# to, using its instructions and the knowledge base of the account (all of it or
# the chosen articles and files), and hands the conversation to a human when it
# cannot help. An agent acts where it is linked while it is
# turned on (`enabled`); turned off, it keeps its links and answers nowhere.
#
# The columns are the published configuration. Changes may wait in `draft`, and
# every published change is kept in `versions` (see Crm::AiAgents::Versions).
#
# An inbox is answered by one agent or by a router (CrmAiRouter), which chooses
# the agent by the subject of the message. An agent may also pass the
# conversation to one of its route targets, which acts in it from then on even
# when it is not linked to that inbox itself. Every call goes through Crm::Ai::Client (monthly budget
# and the account's own key), with the provider and model of the agent. There is
# no default: when the account has no key of that provider, the agent is blocked
# and the conversation goes to a person.
#
# It may answer only in some hours and take only some new conversations
# (CrmAiAgentHours).
#
# How many answers it gives in a conversation is a setting of the inbox
# (inboxes.ai_reply_limit). The columns max_replies_per_conversation and role
# (the triage agent, now a router) are not used.
# == Schema Information
#
# Table name: crm_ai_agents
#
#  id                           :bigint           not null, primary key
#  capabilities                 :jsonb            not null
#  closed_on_holidays           :boolean          default(FALSE), not null
#  draft                        :jsonb
#  draft_base_version           :integer
#  draft_saved_at               :datetime
#  enabled                      :boolean          default(TRUE), not null
#  filters                      :jsonb            not null
#  handoff_message              :text
#  hear_audio                   :boolean          default(FALSE), not null
#  instructions                 :text
#  knowledge                    :text
#  knowledge_file_ids           :bigint           default([]), not null, is an Array
#  knowledge_item_ids           :bigint           default([]), not null, is an Array
#  knowledge_scope              :string(20)       default("all"), not null
#  max_replies_per_conversation :integer          default(20), not null
#  model                        :string(120)
#  name                         :string(80)       not null
#  out_of_hours_message         :text
#  provider                     :string(20)
#  published_version            :integer
#  role                         :string(20)       default("specialist"), not null
#  routing_description          :text
#  schedule                     :jsonb
#  see_images                   :boolean          default(FALSE), not null
#  tool_choices                 :jsonb            not null
#  voice_provider               :string(20)
#  voice_reply                  :string(20)       default("off"), not null
#  voice_speed                  :decimal(3, 2)
#  web_search                   :string(10)       default("account"), not null
#  web_search_provider          :string(20)
#  created_at                   :datetime         not null
#  updated_at                   :datetime         not null
#  account_id                   :bigint           not null
#  agent_bot_id                 :bigint
#  draft_mcp_access_id          :bigint
#  draft_saved_by_id            :bigint
#  handoff_assignee_id          :bigint
#  handoff_team_id              :bigint
#  voice_id                     :string(120)
#
# Indexes
#
#  index_crm_ai_agents_on_account_id  (account_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (draft_mcp_access_id => crm_ai_mcp_accesses.id) ON DELETE => nullify
#  fk_rails_...  (draft_saved_by_id => users.id) ON DELETE => nullify
#
class CrmAiAgent < ApplicationRecord
  MAX_ROUTING_DESCRIPTION = 500
  # handoff is always on; the others are chosen per agent and start off
  # (see Crm::AiAgents::Actions).
  CAPABILITIES = %w[handoff move_card open_case schedule_followup create_reminder add_label].freeze
  ACTIVE_CAPABILITIES = CAPABILITIES
  MAX_INSTRUCTIONS = 8_000
  # What it reads of the base: everything, also what is added later, or only
  # knowledge_item_ids (articles) and knowledge_file_ids.
  KNOWLEDGE_SCOPES = %w[all selected].freeze
  MAX_HANDOFF_MESSAGE = 1_000
  BOT_MARKER = 'crm_ai_agent'.freeze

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
  has_many :router_intents, class_name: 'CrmAiRouterIntent', dependent: :destroy, inverse_of: :crm_ai_agent
  has_many :fallback_routers, class_name: 'CrmAiRouter', foreign_key: :fallback_agent_id, dependent: :nullify, inverse_of: :fallback_agent
  has_many :conversation_agents, class_name: 'CrmAiConversationAgent', dependent: :destroy
  has_many :versions, class_name: 'CrmAiAgentVersion', dependent: :delete_all
  # Articles that only this agent reads.
  has_many :own_knowledge_items, class_name: 'CrmKnowledgeItem', dependent: nil, inverse_of: :crm_ai_agent
  # Who saved the draft: a person or an external AI (one of them).
  belongs_to :draft_saved_by, class_name: 'User', optional: true
  belongs_to :draft_mcp_access, class_name: 'CrmAiMcpAccess', optional: true

  validates :name, presence: { message: ->(*) { error_text(:name_blank) } }, length: { maximum: 80, message: ->(*) { error_text(:name_long) } }
  validates :instructions, length: { maximum: MAX_INSTRUCTIONS, message: ->(*) { error_text(:instructions_long) } }
  validates :knowledge_scope, inclusion: { in: KNOWLEDGE_SCOPES, message: ->(*) { error_text(:knowledge_scope_invalid) } }
  validates :handoff_message, length: { maximum: MAX_HANDOFF_MESSAGE, message: ->(*) { error_text(:handoff_message_long) } }
  validates :routing_description, length: { maximum: MAX_ROUTING_DESCRIPTION, message: ->(*) { error_text(:routing_description_long) } }
  # Only checked when chosen: an agent whose key was removed can still be edited.
  validate :provider_choice_usable, if: -> { new_record? || will_save_change_to_provider? || will_save_change_to_model? }
  validate :capabilities_known
  # Checked when chosen: an agent that names a person who left can still be turned off.
  validate :handoff_team_in_account, if: :will_save_change_to_handoff_team_id?
  validate :handoff_assignee_in_account, if: :will_save_change_to_handoff_assignee_id?
  validate :knowledge_choice_in_base, if: :knowledge_choice_changed?

  before_validation :normalize_capabilities
  before_validation :normalize_provider_choice
  before_validation :normalize_knowledge_choice
  before_validation { self.hear_audio = hear_audio.present? }
  before_validation { self.see_images = see_images.present? }
  # After the checks above, so they keep their order.
  include CrmAiAgentHours
  include CrmAiAgentTools
  include CrmAiAgentWebSearch
  include CrmAiAgentVoice

  before_save :sync_agent_bot
  before_destroy :release_own_knowledge_items
  # First of all: what says where it answers is destroyed with it.
  before_destroy -> { @left_inboxes = answering_inboxes.to_a }, prepend: true
  after_destroy_commit -> { @left_inboxes.each(&:release_bot_conversations_later) }
  after_update_commit -> { Crm::AiAgents::TurnedOffJob.perform_later(self) }, if: -> { saved_change_to_enabled? && !enabled? }

  # Agents turned on and linked directly to this inbox, oldest first.
  def self.answering_in(inbox)
    joins(:crm_ai_agent_inboxes).where(enabled: true, crm_ai_agent_inboxes: { inbox_id: inbox.id }, account_id: inbox.account_id)
                                .order(:id)
  end

  # The agent that answers first in this inbox, or nil when nobody does or the
  # inbox uses an external bot (links made before the exclusive mode are
  # ignored). With a router, the agent it starts with: while the router is off,
  # nobody.
  def self.active_for(inbox)
    return if inbox.nil? || inbox.external_bot_active?

    router = CrmAiRouter.for_inbox(inbox)
    router ? router.entry_agent : answering_in(inbox).first
  end

  # inbox id => the agent active_for gives, for many inboxes at once. The ones
  # nobody answers in, and the external bots, are left out.
  def self.entry_agents(inboxes)
    inboxes = inboxes.reject(&:external_bot_active?)
    linked = CrmAiAgentInbox.joins(:crm_ai_agent).includes(:crm_ai_agent).where(inbox_id: inboxes, crm_ai_agents: { enabled: true })
                            .order(crm_ai_agent_id: :desc).to_h { |link| [link.inbox_id, link.crm_ai_agent] }
    routed = CrmAiRouterInbox.where(inbox_id: inboxes).includes(crm_ai_router: [:fallback_agent, { intents: :crm_ai_agent }])
                             .to_h { |link| [link.inbox_id, link.crm_ai_router.entry_agent] }
    linked.merge(routed).compact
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
    router = CrmAiRouter.for_inbox(inbox)
    with_targets(router ? router.agents.map(&:id) : answering_in(inbox).pluck(:id))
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

  # An article or file that was deleted leaves the choices. An agent left with
  # nothing stays without a base: it never starts reading all of it.
  def self.forget_knowledge(account_id, column, id)
    column = connection.quote_column_name(column)
    chosen = where(account_id: account_id).where("#{column} @> ARRAY[?]::bigint[]", id)
    chosen.update_all(["#{column} = array_remove(#{column}, ?)", id]) # rubocop:disable Rails/SkipsModelValidations
  end

  # The new version of an article takes the place of the old one in the agents that chose it, and
  # in their drafts: turning it on must not leave them without that article. A change of what is
  # published goes to the history, in the name of who turned the article on.
  def self.replace_knowledge_item(account_id, old_id, new_id)
    swap = ->(ids) { ids.include?(old_id) ? ((ids - [old_id]) | [new_id]).sort : ids }
    where(account_id: account_id).where("knowledge_item_ids @> ARRAY[:id]::bigint[] OR draft -> 'knowledge_item_ids' @> :json::jsonb",
                                        id: old_id, json: [old_id].to_json).lock.find_each do |agent|
      draft = agent.draft&.merge('knowledge_item_ids' => swap.call(Array(agent.draft['knowledge_item_ids'])))
      swapped = { knowledge_item_ids: swap.call(agent.knowledge_item_ids), draft: draft }
      next agent.update_columns(swapped) if swapped[:knowledge_item_ids] == agent.knowledge_item_ids # rubocop:disable Rails/SkipsModelValidations

      Crm::AiAgents::Versions.new(agent, user: Current.user).change_with_draft!('article_replaced') { agent.update_columns(swapped) } # rubocop:disable Rails/SkipsModelValidations
    end
  end

  def self.error_text(key)
    I18n.t("crm_ai_agents.errors.#{key}")
  end

  # Routers that can send a conversation to it.
  def routers
    (fallback_routers + router_intents.map(&:crm_ai_router)).uniq.sort_by(&:id)
  end

  # Inboxes where it answers, linked directly or through a router.
  def answering_inboxes
    routed = CrmAiRouterInbox.where(crm_ai_router_id: routers.map(&:id)).select(:inbox_id)
    Inbox.where(id: crm_ai_agent_inboxes.select(:inbox_id)).or(Inbox.where(id: routed)).order(:id)
  end

  def whole_base?
    knowledge_scope == 'all'
  end

  def reads_media?
    hear_audio? || see_images?
  end

  def capability?(name)
    capabilities.include?(name.to_s) && ACTIVE_CAPABILITIES.include?(name.to_s)
  end

  private

  def normalize_capabilities
    self.capabilities = (Array(capabilities).map(&:to_s) | ['handoff']).uniq
    self.routing_description = routing_description.to_s.strip.presence
  end

  def normalize_provider_choice
    self.provider = provider.to_s.strip.downcase.presence
    self.model = model.to_s.strip.presence
  end

  def normalize_knowledge_choice
    self.knowledge_scope = knowledge_scope.to_s.strip.presence || 'all'
    self.knowledge_item_ids = whole_base? ? [] : Array(knowledge_item_ids).compact.uniq.sort
    self.knowledge_file_ids = whole_base? ? [] : Array(knowledge_file_ids).compact.uniq.sort
  end

  def knowledge_choice_changed?
    will_save_change_to_knowledge_scope? || will_save_change_to_knowledge_item_ids? || will_save_change_to_knowledge_file_ids?
  end

  # An old version may come back with nothing left of its choice (context
  # :restore): the agent is then without a base, and its screen says so.
  def knowledge_choice_in_base
    return if whole_base?

    if knowledge_item_ids.empty? && knowledge_file_ids.empty?
      errors.add(:knowledge_item_ids, self.class.error_text(:knowledge_choice_blank)) unless validation_context == :restore
    elsif !offered?(CrmKnowledgeItem, knowledge_item_ids) || !offered?(CrmKnowledgeFile, knowledge_file_ids)
      errors.add(:knowledge_item_ids, self.class.error_text(:knowledge_choice_invalid))
    end
  end

  def offered?(model, ids)
    model.offered_to(self).where(id: ids).count == ids.size
  end

  # What only this agent read must not become everybody's: it stays, turned off.
  def release_own_knowledge_items
    own_knowledge_items.update_all(active: false, crm_ai_agent_id: nil, updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
  end

  def provider_choice_usable
    Crm::Ai::ProviderChoice.new(account, provider, model).errors.each do |attribute, code|
      errors.add(attribute, self.class.error_text(code))
    end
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
