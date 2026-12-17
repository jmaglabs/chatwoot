# Knowledge the daily self-learning run (Crm::Ai::SelfLearning) found in a
# finished conversation. It waits for an administrator: approving creates a
# knowledge item (source 'ai_suggestion'), optionally with edited text;
# rejecting keeps it in the history only. Nothing reaches the AI before that.
class CrmKnowledgeSuggestion < ApplicationRecord
  STATUSES = %w[pending approved rejected].freeze
  MAX_PENDING = 50

  belongs_to :account
  belongs_to :source_conversation, class_name: 'Conversation', optional: true
  belongs_to :knowledge_item, class_name: 'CrmKnowledgeItem', optional: true
  belongs_to :reviewed_by, class_name: 'User', optional: true

  before_validation :strip_text

  validates :title, presence: { message: ->(*) { CrmKnowledgeItem.error_text(:title_blank) } },
                    length: { maximum: CrmKnowledgeItem::MAX_TITLE, message: ->(*) { CrmKnowledgeItem.error_text(:title_long) } }
  validates :content, presence: { message: ->(*) { CrmKnowledgeItem.error_text(:content_blank) } },
                      length: { maximum: CrmKnowledgeItem::MAX_CONTENT, message: ->(*) { CrmKnowledgeItem.error_text(:content_long) } }
  validates :status, inclusion: { in: STATUSES }

  scope :pending, -> { where(status: 'pending') }
  scope :reviewed, -> { where(status: %w[approved rejected]) }
  scope :recent_first, -> { order(created_at: :desc, id: :desc) }

  def pending?
    status == 'pending'
  end

  # Creates the knowledge item and marks the suggestion approved, in one
  # transaction. Raises ActiveRecord::RecordInvalid when the item is invalid
  # (blank, too long, knowledge base full) or the suggestion was reviewed.
  def approve!(user:, title: nil, content: nil)
    transaction do
      lock!
      ensure_pending!
      item = CrmKnowledgeItem.create!(account: account, title: title.presence || self.title,
                                      content: content.presence || self.content, source: 'ai_suggestion',
                                      created_by: user, updated_by: user)
      update!(status: 'approved', knowledge_item: item, reviewed_by: user, reviewed_at: Time.current)
      item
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

  def ensure_pending!
    return if pending?

    errors.add(:status, I18n.t('crm_knowledge.errors.already_reviewed'))
    raise ActiveRecord::RecordInvalid, self
  end

  def strip_text
    self.title = title.to_s.strip
    self.content = content.to_s.strip
  end
end
