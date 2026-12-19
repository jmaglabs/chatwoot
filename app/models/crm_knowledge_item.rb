# An article of the account knowledge base: prices, policies, opening hours,
# how-tos. The AI agents and the "Sugerir resposta" button read the active items
# (Crm::Ai::Context picks the ones that match the conversation when they do not
# all fit); an agent may read only the chosen ones (CrmAiAgent#knowledge_scope).
# Administrators keep them. An item with a `crm_ai_agent` is read by that agent
# alone: the text it had before the base.
class CrmKnowledgeItem < ApplicationRecord
  SOURCES = %w[manual ai_suggestion].freeze
  MAX_TITLE = 150
  MAX_CONTENT = 4_000
  # Articles and files (CrmKnowledgeFile) together.
  MAX_PER_ACCOUNT = 300

  belongs_to :account
  belongs_to :created_by, class_name: 'User', optional: true
  belongs_to :updated_by, class_name: 'User', optional: true
  belongs_to :crm_ai_agent, optional: true

  before_validation :strip_text

  validates :title, presence: { message: ->(*) { error_text(:title_blank) } },
                    length: { maximum: MAX_TITLE, message: ->(*) { error_text(:title_long) } }
  validates :content, presence: { message: ->(*) { error_text(:content_blank) } },
                      length: { maximum: MAX_CONTENT, message: ->(*) { error_text(:content_long) } }
  validates :source, inclusion: { in: SOURCES }
  validate :account_limit, on: :create

  after_destroy -> { CrmAiAgent.forget_knowledge(account_id, :knowledge_item_ids, id) }

  scope :active, -> { where(active: true) }
  # What can be chosen for this agent.
  scope :offered_to, ->(agent) { where(account_id: agent.account_id, crm_ai_agent_id: [nil, agent.id]) }
  scope :recent_first, -> { order(updated_at: :desc, id: :desc) }

  # What this agent may read. Without one, all that is not of a single agent.
  def self.readable_by(agent)
    return where(crm_ai_agent_id: nil) if agent.nil?

    agent.whole_base? ? offered_to(agent) : offered_to(agent).where(id: agent.knowledge_item_ids)
  end

  def self.error_text(key)
    I18n.t("crm_knowledge.errors.#{key}", max: MAX_PER_ACCOUNT)
  end

  def self.base_full?(account_id)
    [self, CrmKnowledgeFile].sum { |model| model.where(account_id: account_id).count } >= MAX_PER_ACCOUNT
  end

  private

  def strip_text
    self.title = title.to_s.strip
    self.content = content.to_s.strip
  end

  def account_limit
    errors.add(:base, self.class.error_text(:too_many)) if account && self.class.base_full?(account_id)
  end
end
