# == Schema Information
#
# Table name: crm_ai_provider_keys
#
#  id                 :bigint           not null, primary key
#  api_base_url       :string(2048)
#  api_key            :text             not null
#  api_key_hint       :string(8)
#  api_key_updated_at :datetime
#  provider           :string(20)       not null
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#  account_id         :bigint           not null
#
# The account's own key of one AI provider (Configurações > Inteligência artificial), encrypted.
# An account can have several per provider (CrmAiAccountKey); AI agents and the list of the main AI choose
# among them. Removing a key destroys the row: whoever used it moves to the next key of the provider or
# to the main AI of the account (Crm::Ai::AccountChain), and stops when there is neither.
class CrmAiProviderKey < ApplicationRecord
  include CrmAiAccountKey

  MIN_API_KEY_LENGTH = 12
  MAX_API_KEY_LENGTH = 500
  HINT_LENGTH = 4
  # A key itself is never audited, only its last characters.
  AUDITED_ATTRIBUTES = %w[provider name api_key_hint api_key_updated_at api_base_url].freeze

  belongs_to :account

  encrypts :api_key

  audited associated_with: :account, only: AUDITED_ATTRIBUTES.map(&:to_sym), on: %i[create update destroy]

  validates :provider, inclusion: { in: Crm::Ai::AccountProvider::KEY_PROVIDERS, message: ->(*) { CrmAiSetting.error_text(:provider_invalid) } }
  validates :api_key, presence: { message: ->(*) { CrmAiSetting.error_text(:api_key_blank) } }
  validates :api_key, length: { in: MIN_API_KEY_LENGTH..MAX_API_KEY_LENGTH, message: ->(*) { CrmAiSetting.error_text(:api_key_invalid) } },
                      format: { without: /\s/, message: ->(*) { CrmAiSetting.error_text(:api_key_invalid) } }, allow_blank: true
  validate :api_key_needs_encryption
  validate :api_base_url_allowed

  before_validation :normalize
  before_validation :stamp_api_key
  after_destroy :clear_previous_columns
  after_save :keep_previous_columns

  private

  def normalize
    self.provider = provider.to_s.strip.downcase.presence
    self.api_key = api_key.to_s.strip.presence if api_key_changed?
    self.api_base_url = api_base_url.to_s.strip.delete_suffix('/').presence
  end

  # Only the last characters are kept in clear, for the screen and the audit log.
  def stamp_api_key
    return unless api_key_changed?

    self.api_key_hint = api_key&.last(HINT_LENGTH)
    self.api_key_updated_at = Time.current
  end

  def api_key_needs_encryption
    return if CrmAiSetting.encryption_available? || !api_key_changed? || api_key.blank?

    errors.add(:api_key, CrmAiSetting.error_text(:encryption_unavailable))
  end

  def api_base_url_allowed
    return if api_base_url.blank? || !api_base_url_changed?

    violation = Integrations::ExternalContactLookup::EndpointPolicy.violation(api_base_url)
    errors.add(:api_base_url, CrmAiSetting.error_text("api_base_url_#{violation}")) if violation
  end

  # The columns that kept the only key of the account before this table. They are still written so
  # that going back to the previous image finds the current key, and cleared so that a removed key
  # is not kept anywhere. Of several keys of the provider, the first one. Nothing else reads them.
  def keep_previous_columns
    return if self.class.for(account, provider)&.id != id

    setting = CrmAiSetting.find_by(account_id: account_id)
    return if setting.nil? || (setting.api_key_present? && !previous_provider?(setting))

    setting.update_columns(provider: provider, api_key: api_key, api_key_hint: api_key_hint, # rubocop:disable Rails/SkipsModelValidations
                           api_key_updated_at: api_key_updated_at, api_base_url: api_base_url)
  end

  def clear_previous_columns
    setting = CrmAiSetting.find_by(account_id: account_id)
    return if setting.nil? || !previous_provider?(setting)

    following = self.class.for(account, provider)
    return following.send(:keep_previous_columns) if following

    setting.update_columns(api_key: nil, api_key_hint: nil, api_key_updated_at: nil, api_base_url: nil) # rubocop:disable Rails/SkipsModelValidations
  end

  def previous_provider?(setting)
    (setting.provider.presence || Crm::Ai::AccountProvider::DEFAULT_PROVIDER) == provider
  end
end
