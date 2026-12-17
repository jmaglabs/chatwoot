# Something the daily self-learning run (Crm::Ai::SelfLearning) found in a
# finished conversation, waiting for an administrator:
#   - kind 'knowledge': a company fact; approving creates a knowledge item;
#   - kind 'contact_memory': a note about the conversation's contact;
#     approving creates a contact memory. Deleted with the contact.
# Both may be approved with edited text; rejecting keeps them in the history
# only. Nothing reaches the AI before an administrator approves it.
class CrmKnowledgeSuggestion < ApplicationRecord
  KINDS = %w[knowledge contact_memory].freeze
  STATUSES = %w[pending approved rejected].freeze
  MAX_PENDING = 50

  belongs_to :account
  belongs_to :contact, optional: true
  belongs_to :source_conversation, class_name: 'Conversation', optional: true
  belongs_to :knowledge_item, class_name: 'CrmKnowledgeItem', optional: true
  belongs_to :contact_memory, class_name: 'CrmContactMemory', optional: true
  belongs_to :reviewed_by, class_name: 'User', optional: true

  before_validation :strip_text

  validates :kind, inclusion: { in: KINDS }
  validates :status, inclusion: { in: STATUSES }
  validate :text_limits
  validate :contact_rules

  scope :pending, -> { where(status: 'pending') }
  scope :reviewed, -> { where(status: %w[approved rejected]) }
  scope :recent_first, -> { order(created_at: :desc, id: :desc) }
  scope :knowledge, -> { where(kind: 'knowledge') }
  scope :contact_memories, -> { where(kind: 'contact_memory') }

  def self.queue_full?(account)
    where(account_id: account.id).pending.count >= MAX_PENDING
  end

  def pending?
    status == 'pending'
  end

  def contact_memory_kind?
    kind == 'contact_memory'
  end

  # Creates the knowledge item or contact memory and marks the suggestion
  # approved, in one transaction; returns the new record. Raises
  # ActiveRecord::RecordInvalid when it is invalid (blank, too long, limit
  # reached) or the suggestion was already reviewed.
  def approve!(user:, title: nil, content: nil)
    transaction do
      lock!
      ensure_pending!
      text = content.presence || self.content
      record = contact_memory_kind? ? create_memory!(user, text) : create_item!(user, title.presence || self.title, text)
      link = contact_memory_kind? ? :contact_memory : :knowledge_item
      update!({ :status => 'approved', :reviewed_by => user, :reviewed_at => Time.current, link => record }
                .merge(approved_text(record)))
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
    contact_memory_kind? ? { content: record.content } : { title: record.title, content: record.content }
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
      errors.add(:content, CrmContactMemory.error_text(:content_blank)) if content.blank?
      errors.add(:content, CrmContactMemory.error_text(:content_long)) if content.length > CrmContactMemory::MAX_CONTENT
    else
      knowledge_text_limits
    end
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
end
