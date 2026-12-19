# An article of the account knowledge base: prices, policies, opening hours,
# how-tos. Every AI agent of the account and the "Sugerir resposta" button read
# the active items (Crm::Ai::Context picks the ones that match the
# conversation when they do not all fit). Administrators keep them.
class CrmKnowledgeItem < ApplicationRecord
  # mcp: written by an external AI (mcp_access); it starts turned off.
  SOURCES = %w[manual ai_suggestion mcp].freeze
  MAX_TITLE = 150
  MAX_CONTENT = 4_000
  MAX_PER_ACCOUNT = 300

  belongs_to :account
  belongs_to :created_by, class_name: 'User', optional: true
  belongs_to :updated_by, class_name: 'User', optional: true
  belongs_to :mcp_access, class_name: 'CrmAiMcpAccess', optional: true
  # The article this one is a new version of. Turning this one on turns the old one off.
  belongs_to :replaces, class_name: 'CrmKnowledgeItem', optional: true

  before_validation :strip_text
  after_save :turn_replaced_off, if: -> { replaces_id && active? }

  validates :title, presence: { message: ->(*) { error_text(:title_blank) } },
                    length: { maximum: MAX_TITLE, message: ->(*) { error_text(:title_long) } }
  validates :content, presence: { message: ->(*) { error_text(:content_blank) } },
                      length: { maximum: MAX_CONTENT, message: ->(*) { error_text(:content_long) } }
  validates :source, inclusion: { in: SOURCES }
  validate :account_limit, on: :create

  scope :active, -> { where(active: true) }
  scope :recent_first, -> { order(updated_at: :desc, id: :desc) }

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

  private

  def turn_replaced_off
    old = self.class.find_by(id: replaces_id, account_id: account_id)
    old&.update!(active: false)
    update_columns(replaces_id: nil) # rubocop:disable Rails/SkipsModelValidations
  end

  def strip_text
    self.title = title.to_s.strip
    self.content = content.to_s.strip
  end

  def account_limit
    return if account.nil?
    return if self.class.where(account_id: account_id).count < MAX_PER_ACCOUNT

    errors.add(:base, self.class.error_text(:too_many))
  end
end
