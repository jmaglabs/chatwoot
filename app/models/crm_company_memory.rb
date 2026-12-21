# One short fact of the company that every AI agent of the account knows in
# every answer: opening hours, address, how the company speaks. Long material
# belongs in the knowledge base (CrmKnowledgeItem), which an agent may read only
# in part. Written by administrators, or suggested by the daily self-learning
# and approved by one of them (CrmKnowledgeSuggestion).
# All of it goes in every call to the AI, so it is kept short and few.
# == Schema Information
#
# Table name: crm_company_memories
#
#  id            :bigint           not null, primary key
#  active        :boolean          default(TRUE), not null
#  content       :text             not null
#  source        :string(20)       default("manual"), not null
#  valid_until   :date
#  created_at    :datetime         not null
#  updated_at    :datetime         not null
#  account_id    :bigint           not null
#  created_by_id :bigint
#  updated_by_id :bigint
#
# Indexes
#
#  index_crm_company_memories_on_account_created  (account_id,created_at)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (created_by_id => users.id) ON DELETE => nullify
#  fk_rails_...  (updated_by_id => users.id) ON DELETE => nullify
#
class CrmCompanyMemory < ApplicationRecord
  SOURCES = %w[manual ai_suggestion].freeze
  MAX_CONTENT = 300
  MAX_PER_ACCOUNT = 30

  belongs_to :account
  belongs_to :created_by, class_name: 'User', optional: true
  belongs_to :updated_by, class_name: 'User', optional: true

  before_validation { self.content = content.to_s.squish }

  validates :content, presence: { message: ->(*) { error_text(:content_blank) } },
                      length: { maximum: MAX_CONTENT, message: ->(*) { error_text(:content_long) } }
  validates :source, inclusion: { in: SOURCES }
  validate :valid_until_is_a_date
  validate :account_limit, on: :create

  scope :oldest_first, -> { order(:created_at, :id) }

  # What the AI reads now.
  def self.in_use(account)
    today = today_for(account)
    where(account_id: account.id, active: true).where('valid_until IS NULL OR valid_until >= ?', today).oldest_first
  end

  def self.today_for(account)
    Time.current.in_time_zone(Crm::Ai::Budget.timezone_for(account)).to_date
  end

  def self.error_text(key)
    I18n.t("crm_company_memories.errors.#{key}", max: MAX_PER_ACCOUNT)
  end

  # It holds through its last day.
  def expired?
    valid_until.present? && valid_until < self.class.today_for(account)
  end

  private

  # A text that is not a date would be saved as "always holds", and "infinity" is no day to show.
  def valid_until_is_a_date
    return if valid_until_before_type_cast.blank? || (valid_until.is_a?(Date) && valid_until.year.between?(1, 9999))

    errors.add(:valid_until, self.class.error_text(:valid_until_invalid))
  end

  def account_limit
    return if self.class.where(account_id: account_id).count < MAX_PER_ACCOUNT

    errors.add(:base, self.class.error_text(:too_many))
  end
end
