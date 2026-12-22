# == Schema Information
#
# Table name: crm_ai_web_search_keys
#
#  id                 :bigint           not null, primary key
#  api_key            :text             not null
#  api_key_hint       :string(8)
#  api_key_updated_at :datetime
#  enabled            :boolean          default(TRUE), not null
#  monthly_limit      :integer
#  provider           :string(20)       not null
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#  account_id         :bigint           not null
#
# The account's key of one web search service (Configurações da IA > Integrações
# de pesquisa na web), encrypted like the AI keys. Turned off, it stays saved and
# no agent uses it. Only the last characters ever come back. monthly_limit: the
# most searches per month (account time zone); empty means no limit.
class CrmAiWebSearchKey < ApplicationRecord
  MIN_API_KEY_LENGTH = 8
  MAX_API_KEY_LENGTH = 500
  HINT_LENGTH = 4
  MAX_MONTHLY_LIMIT = 1_000_000
  AUDITED_ATTRIBUTES = %w[provider api_key_hint api_key_updated_at enabled monthly_limit].freeze

  belongs_to :account

  encrypts :api_key

  audited associated_with: :account, only: AUDITED_ATTRIBUTES.map(&:to_sym), on: %i[create update destroy]

  validates :provider, inclusion: { in: Crm::Ai::WebSearch::PROVIDER_IDS, message: ->(*) { CrmAiSetting.error_text(:web_search_provider_invalid) } },
                       uniqueness: { scope: :account_id }
  validates :api_key, presence: { message: ->(*) { CrmAiSetting.error_text(:api_key_blank) } }
  validates :api_key, length: { in: MIN_API_KEY_LENGTH..MAX_API_KEY_LENGTH, message: ->(*) { CrmAiSetting.error_text(:web_search_api_key_invalid) } },
                      format: { without: /\s/, message: ->(*) { CrmAiSetting.error_text(:web_search_api_key_invalid) } }, allow_blank: true
  validates :monthly_limit, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: MAX_MONTHLY_LIMIT }, allow_nil: true
  validate :api_key_needs_encryption

  before_validation :normalize
  before_validation :stamp_api_key

  scope :usable, -> { where(enabled: true) }

  def self.for(account, provider)
    find_by(account_id: account.id, provider: provider) if provider.present?
  end

  # Providers of the account with a key that is turned on, in the order of the screen.
  def self.usable_providers(account)
    ids = usable.where(account_id: account.id).pluck(:provider)
    Crm::Ai::WebSearch::PROVIDER_IDS & ids
  end

  # Searches that worked this month (the ones the service charges), from the
  # usage rows of Custos e execuções.
  def searches_this_month
    CrmAiUsage.where(account_id: account_id, feature: Crm::Ai::WebSearch::FEATURE, provider: provider, status: 'ok')
              .created_between(Crm::Ai::Budget.new(account).month_range).count
  end

  def monthly_limit_reached?
    monthly_limit.present? && searches_this_month >= monthly_limit
  end

  private

  def normalize
    self.provider = provider.to_s.strip.downcase.presence
    self.api_key = api_key.to_s.strip.presence if api_key_changed?
  end

  def stamp_api_key
    return unless api_key_changed?

    self.api_key_hint = api_key&.last(HINT_LENGTH)
    self.api_key_updated_at = Time.current
  end

  def api_key_needs_encryption
    return if CrmAiSetting.encryption_available? || !api_key_changed? || api_key.blank?

    errors.add(:api_key, CrmAiSetting.error_text(:encryption_unavailable))
  end
end
