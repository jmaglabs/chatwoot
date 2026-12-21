# Something the daily self-learning run (Crm::Ai::SelfLearning) found in a
# finished conversation, waiting for an administrator:
#   - kind 'knowledge': a company fact; approving creates a knowledge item;
#   - kind 'contact_memory': a note about the conversation's contact;
#     approving creates a contact memory. Deleted with the contact.
#   - kind 'company_memory': a short fact every AI agent should know; approving
#     creates a company memory.
#   - kind 'instruction' (Crm::Ai::InstructionCoach): a general rule for one
#     AI agent, found in a conversation the agent could not solve; title is
#     the short reason, content the text to add. Approving appends the text
#     to the agent's instructions. Deleted with the agent.
# All may be approved with edited text; rejecting keeps them in the history
# only. Nothing reaches the AI before an administrator approves it.
# == Schema Information
#
# Table name: crm_knowledge_suggestions
#
#  id                     :bigint           not null, primary key
#  content                :text             not null
#  kind                   :string(20)       default("knowledge"), not null
#  reviewed_at            :datetime
#  status                 :string(20)       default("pending"), not null
#  title                  :string(150)
#  created_at             :datetime         not null
#  updated_at             :datetime         not null
#  account_id             :bigint           not null
#  company_memory_id      :bigint
#  contact_id             :bigint
#  contact_memory_id      :bigint
#  crm_ai_agent_id        :bigint
#  knowledge_item_id      :bigint
#  reviewed_by_id         :bigint
#  source_conversation_id :bigint
#
# Indexes
#
#  index_crm_knowledge_suggestions_on_account_status_created  (account_id,status,created_at)
#  index_crm_knowledge_suggestions_on_contact_id              (contact_id)
#  index_crm_knowledge_suggestions_on_crm_ai_agent_id         (crm_ai_agent_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (company_memory_id => crm_company_memories.id) ON DELETE => nullify
#  fk_rails_...  (contact_id => contacts.id) ON DELETE => cascade
#  fk_rails_...  (contact_memory_id => crm_contact_memories.id) ON DELETE => nullify
#  fk_rails_...  (crm_ai_agent_id => crm_ai_agents.id) ON DELETE => cascade
#  fk_rails_...  (knowledge_item_id => crm_knowledge_items.id) ON DELETE => nullify
#  fk_rails_...  (reviewed_by_id => users.id) ON DELETE => nullify
#  fk_rails_...  (source_conversation_id => conversations.id) ON DELETE => nullify
#
class CrmKnowledgeSuggestion < ApplicationRecord
  KINDS = %w[knowledge contact_memory company_memory instruction].freeze
  STATUSES = %w[pending approved rejected].freeze
  MAX_PENDING = 50
  MAX_INSTRUCTION = 1_000

  belongs_to :account
  belongs_to :contact, optional: true
  belongs_to :source_conversation, class_name: 'Conversation', optional: true
  belongs_to :knowledge_item, class_name: 'CrmKnowledgeItem', optional: true
  belongs_to :contact_memory, class_name: 'CrmContactMemory', optional: true
  belongs_to :company_memory, class_name: 'CrmCompanyMemory', optional: true
  belongs_to :crm_ai_agent, optional: true
  belongs_to :reviewed_by, class_name: 'User', optional: true

  before_validation :strip_text

  validates :kind, inclusion: { in: KINDS }
  validates :status, inclusion: { in: STATUSES }
  validate :text_limits
  validate :contact_rules
  validate :agent_rules

  scope :pending, -> { where(status: 'pending') }
  scope :reviewed, -> { where(status: %w[approved rejected]) }
  scope :recent_first, -> { order(created_at: :desc, id: :desc) }
  scope :knowledge, -> { where(kind: 'knowledge') }
  scope :contact_memories, -> { where(kind: 'contact_memory') }
  scope :company_memories, -> { where(kind: 'company_memory') }
  scope :instructions, -> { where(kind: 'instruction') }

  def self.queue_full?(account)
    where(account_id: account.id).pending.count >= MAX_PENDING
  end

  def self.error_text(key)
    I18n.t("crm_knowledge.errors.#{key}")
  end

  def pending?
    status == 'pending'
  end

  def contact_memory_kind?
    kind == 'contact_memory'
  end

  def company_memory_kind?
    kind == 'company_memory'
  end

  def instruction_kind?
    kind == 'instruction'
  end

  # Creates the knowledge item or the memory (or, for an instruction,
  # adds the text to the agent's instructions) and marks the suggestion
  # approved, in one transaction; returns the new record (the agent for an
  # instruction). Raises ActiveRecord::RecordInvalid when it is invalid
  # (blank, too long, limit reached) or the suggestion was already reviewed.
  def approve!(user:, title: nil, content: nil)
    transaction do
      lock!
      ensure_pending!
      next approve_instruction!(user, title, content) if instruction_kind?

      text = content.presence || self.content
      record = create_record!(user, title.presence || self.title, text)
      update!({ status: 'approved', reviewed_by: user, reviewed_at: Time.current }.merge(link_to(record), approved_text(record)))
      record
    end
  end

  def reject!(user:)
    transaction do
      lock!
      ensure_pending!
      update!(status: 'rejected', reviewed_by: user, reviewed_at: Time.current)
    end
  end

  private

  # The edited text is checked like a new suggestion, then appended to the
  # agent's instructions after a blank line, with the agent locked so two
  # approvals at the same time cannot lose each other's text.
  def approve_instruction!(user, title, content)
    assign_attributes(title: title.presence || self.title, content: content.presence || self.content)
    raise ActiveRecord::RecordInvalid, self unless valid?

    agent = crm_ai_agent
    versions = Crm::AiAgents::Versions.new(agent, user: user)
    versions.change!('suggestion') do
      instructions = [agent.instructions.to_s.strip.presence, self.content].compact.join("\n\n")
      instructions_full! if instructions.length > CrmAiAgent::MAX_INSTRUCTIONS
      agent.update!(instructions: instructions)
    end
    versions.add_to_draft!(self.content)
    update!(status: 'approved', reviewed_by: user, reviewed_at: Time.current)
    agent
  end

  def instructions_full!
    errors.add(:content, self.class.error_text(:instructions_full))
    raise ActiveRecord::RecordInvalid, self
  end

  def create_record!(user, title, text)
    return create_memory!(user, text) if contact_memory_kind?
    return create_company_memory!(user, text) if company_memory_kind?

    create_item!(user, title, text)
  end

  def link_to(record)
    return { contact_memory: record } if contact_memory_kind?

    company_memory_kind? ? { company_memory: record } : { knowledge_item: record }
  end

  def create_company_memory!(user, text)
    CrmCompanyMemory.create!(account: account, content: text, source: 'ai_suggestion', created_by: user, updated_by: user)
  end

  def create_item!(user, title, text)
    CrmKnowledgeItem.create!(account: account, title: title, content: text, source: 'ai_suggestion',
                             created_by: user, updated_by: user)
  end

  def create_memory!(user, text)
    CrmContactMemory.create!(account: account, contact: contact, content: text, source: 'ai_suggestion',
                             created_by: user, source_conversation: source_conversation)
  end

  # The history shows the text that was saved, including an admin's edits.
  def approved_text(record)
    contact_memory_kind? || company_memory_kind? ? { content: record.content } : { title: record.title, content: record.content }
  end

  def ensure_pending!
    return if pending?

    errors.add(:status, I18n.t('crm_knowledge.errors.already_reviewed'))
    raise ActiveRecord::RecordInvalid, self
  end

  def strip_text
    self.title = title.to_s.strip.presence
    self.content = content.to_s.strip
  end

  # Same limits and texts as the record an approval creates.
  def text_limits
    if contact_memory_kind?
      memory_text_limits(CrmContactMemory)
    elsif company_memory_kind?
      memory_text_limits(CrmCompanyMemory)
    elsif instruction_kind?
      instruction_text_limits
    else
      knowledge_text_limits
    end
  end

  def memory_text_limits(model)
    errors.add(:content, model.error_text(:content_blank)) if content.blank?
    errors.add(:content, model.error_text(:content_long)) if content.length > model::MAX_CONTENT
  end

  def instruction_text_limits
    errors.add(:title, self.class.error_text(:instruction_title_blank)) if title.blank?
    errors.add(:title, CrmKnowledgeItem.error_text(:title_long)) if title.to_s.length > CrmKnowledgeItem::MAX_TITLE
    errors.add(:content, self.class.error_text(:instruction_content_blank)) if content.blank?
    errors.add(:content, self.class.error_text(:instruction_content_long)) if content.length > MAX_INSTRUCTION
  end

  def knowledge_text_limits
    errors.add(:title, CrmKnowledgeItem.error_text(:title_blank)) if title.blank?
    errors.add(:title, CrmKnowledgeItem.error_text(:title_long)) if title.to_s.length > CrmKnowledgeItem::MAX_TITLE
    errors.add(:content, CrmKnowledgeItem.error_text(:content_blank)) if content.blank?
    errors.add(:content, CrmKnowledgeItem.error_text(:content_long)) if content.length > CrmKnowledgeItem::MAX_CONTENT
  end

  def contact_rules
    return unless contact_memory_kind?
    return if contact.present? && contact.account_id == account_id

    errors.add(:contact_id, CrmContactMemory.error_text(:contact_invalid))
  end

  def agent_rules
    return unless instruction_kind?
    return if crm_ai_agent.present? && crm_ai_agent.account_id == account_id

    errors.add(:crm_ai_agent_id, self.class.error_text(:agent_invalid))
  end
end
