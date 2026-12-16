# An AI agent of the account: answers customers in the chosen inboxes using
# its instructions and knowledge text, and hands the conversation to a human
# when it cannot help. Off by default; every call goes through Crm::Ai::Client
# (account switch, monthly budget and Super Admin key).
class CrmAiAgent < ApplicationRecord
  CAPABILITIES = %w[handoff move_card open_case schedule_followup].freeze
  # Capabilities that work today; the others are planned and ignored.
  ACTIVE_CAPABILITIES = %w[handoff].freeze
  MAX_INSTRUCTIONS = 8_000
  MAX_KNOWLEDGE = 30_000
  MAX_HANDOFF_MESSAGE = 1_000
  BOT_MARKER = 'crm_ai_agent'.freeze

  belongs_to :account
  belongs_to :agent_bot, optional: true
  belongs_to :handoff_team, class_name: 'Team', optional: true
  belongs_to :handoff_assignee, class_name: 'User', optional: true
  has_many :crm_ai_agent_inboxes, dependent: :destroy
  has_many :inboxes, through: :crm_ai_agent_inboxes
  has_many :handoffs, class_name: 'CrmAiHandoff', dependent: :nullify

  validates :name, presence: { message: ->(*) { error_text(:name_blank) } }, length: { maximum: 80, message: ->(*) { error_text(:name_long) } }
  validates :instructions, length: { maximum: MAX_INSTRUCTIONS, message: ->(*) { error_text(:instructions_long) } }
  validates :knowledge, length: { maximum: MAX_KNOWLEDGE, message: ->(*) { error_text(:knowledge_long) } }
  validates :handoff_message, length: { maximum: MAX_HANDOFF_MESSAGE, message: ->(*) { error_text(:handoff_message_long) } }
  validates :max_replies_per_conversation,
            numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 200, message: ->(*) { error_text(:reply_limit_invalid) } }
  validate :capabilities_known
  validate :handoff_team_in_account
  validate :handoff_assignee_in_account

  before_validation :normalize_capabilities
  before_save :sync_agent_bot

  scope :enabled, -> { where(enabled: true) }

  # The enabled agent that answers in this inbox, or nil.
  def self.active_for(inbox)
    return if inbox.nil?

    enabled.joins(:crm_ai_agent_inboxes).find_by(crm_ai_agent_inboxes: { inbox_id: inbox.id }, account_id: inbox.account_id)
  end

  def self.error_text(key)
    I18n.t("crm_ai_agents.errors.#{key}")
  end

  def capability?(name)
    capabilities.include?(name.to_s) && ACTIVE_CAPABILITIES.include?(name.to_s)
  end

  private

  def normalize_capabilities
    self.capabilities = (Array(capabilities).map(&:to_s) | ['handoff']).uniq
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
