# An article of the account knowledge base: prices, policies, opening hours,
# how-tos. The AI agents and the "Sugerir resposta" button read the active items
# (Crm::Ai::Context picks the ones that match the conversation when they do not
# all fit); an agent may read only the chosen ones (CrmAiAgent#knowledge_scope).
# Administrators keep them. An item with a `crm_ai_agent` is read by that agent
# alone: the text it had before the base.
class CrmKnowledgeItem < ApplicationRecord
  include CrmKnowledgeSubject

  logs_activity name: :title

  # mcp: written by an external AI (mcp_access); it starts turned off.
  SOURCES = %w[manual ai_suggestion mcp].freeze
  MAX_TITLE = 150
  # Long enough not to split a subject. What goes in a prompt has its own room (Crm::Knowledge::Passages).
  MAX_CONTENT = 20_000
  # Articles and files (CrmKnowledgeFile) together.
  MAX_PER_ACCOUNT = 300

  belongs_to :account
  belongs_to :created_by, class_name: 'User', optional: true
  belongs_to :updated_by, class_name: 'User', optional: true
  belongs_to :crm_ai_agent, optional: true
  belongs_to :mcp_access, class_name: 'CrmAiMcpAccess', optional: true
  # The article this one is a new version of. Turning this one on turns the old one off.
  belongs_to :replaces, class_name: 'CrmKnowledgeItem', optional: true

  before_validation :strip_text
  after_destroy -> { CrmAiAgent.forget_knowledge(account_id, :knowledge_item_ids, id) }
  after_destroy -> { InstagramCommentAgent.forget_knowledge(account_id, :knowledge_item_ids, id) }
  after_save :turn_replaced_off, if: -> { replaces_id && active? }

  validates :title, presence: { message: ->(*) { error_text(:title_blank) } },
                    length: { maximum: MAX_TITLE, message: ->(*) { error_text(:title_long) } }
  validates :content, presence: { message: ->(*) { error_text(:content_blank) } },
                      length: { maximum: MAX_CONTENT, message: ->(*) { error_text(:content_long) } }
  validates :source, inclusion: { in: SOURCES }
  validate :account_limit, on: :create
  # A new article nobody filed gets its subject from the AI. The ones of a file come with the one the person saw.
  after_create_commit -> { Crm::Knowledge::SubjectsJob.perform_later(account_id, [id], []) },
                      if: -> { subject.blank? && file_name.blank? }

  scope :active, -> { where(active: true) }
  # What can be chosen for this agent.
  # An article of one agent is read only by it; the comment agent (InstagramCommentAgent) reads none of those.
  scope :offered_to, ->(agent) { where(account_id: agent.account_id, crm_ai_agent_id: [nil, (agent.id if agent.is_a?(CrmAiAgent))].uniq) }
  scope :recent_first, -> { order(updated_at: :desc, id: :desc) }

  # What this agent may read. Without one, all that is not of a single agent.
  def self.readable_by(agent)
    return where(crm_ai_agent_id: nil) if agent.nil?

    agent.whole_base? ? offered_to(agent) : offered_to(agent).where(id: agent.knowledge_item_ids)
  end

  def self.error_text(key)
    I18n.t("crm_knowledge.errors.#{key}", max: MAX_PER_ACCOUNT)
  end

  # Written by an external AI and still turned off.
  def waiting_review?
    source == 'mcp' && !active?
  end

  # Changes with this text and with the article it replaces.
  def review_revision
    Digest::SHA256.hexdigest([self, replaces].compact.map { |item| [item.id, item.title, item.content, item.updated_at.to_f] }.to_json).first(16)
  end

  # The article it replaces was changed after the new version was proposed: turning this one on loses that change.
  def replaced_changed?
    replaces.present? && replaces.updated_at > created_at
  end

  def self.base_full?(account_id)
    [self, CrmKnowledgeFile].sum { |model| model.where(account_id: account_id).count } >= MAX_PER_ACCOUNT
  end

  private

  def turn_replaced_off
    old = self.class.find_by(id: replaces_id, account_id: account_id)
    if old
      old.update!(active: false)
      # The new version stays where the old one was filed.
      self.subject ||= old.subject
      CrmAiAgent.replace_knowledge_item(account_id, old.id, id)
      InstagramCommentAgent.replace_knowledge_item(account_id, old.id, id)
    end
    update_columns(replaces_id: nil, subject: subject) # rubocop:disable Rails/SkipsModelValidations
  end

  def strip_text
    self.title = title.to_s.strip
    self.content = content.to_s.strip
  end

  def account_limit
    errors.add(:base, self.class.error_text(:too_many)) if account && self.class.base_full?(account_id)
  end
end
