# Something the team knows about a contact that the AI should remember in
# that contact's conversations ("prefers a call after 6 pm", "client since
# 2022"). People of the account add and remove them in the contact panel; the
# daily self-learning (Fase 1.5) only suggests them for an admin to approve.
# Deleted with the contact.
class CrmContactMemory < ApplicationRecord
  logs_activity only: %i[content], refs: -> { { contact_id: contact_id } }

  SOURCES = %w[manual ai_suggestion].freeze
  MAX_CONTENT = 500
  MAX_PER_CONTACT = 30

  belongs_to :account
  belongs_to :contact
  belongs_to :created_by, class_name: 'User', optional: true
  belongs_to :source_conversation, class_name: 'Conversation', optional: true

  before_validation { self.content = content.to_s.strip }

  validates :content, presence: { message: ->(*) { error_text(:content_blank) } },
                      length: { maximum: MAX_CONTENT, message: ->(*) { error_text(:content_long) } }
  validates :source, inclusion: { in: SOURCES }
  validate :contact_in_account
  validate :contact_limit, on: :create

  scope :oldest_first, -> { order(:created_at, :id) }

  def self.error_text(key)
    I18n.t("crm_contact_memories.errors.#{key}", max: MAX_PER_CONTACT)
  end

  private

  def contact_in_account
    return if contact.nil? || contact.account_id == account_id

    errors.add(:contact_id, self.class.error_text(:contact_invalid))
  end

  def contact_limit
    return if contact_id.nil?
    return if self.class.where(contact_id: contact_id).count < MAX_PER_CONTACT

    errors.add(:base, self.class.error_text(:too_many))
  end
end
