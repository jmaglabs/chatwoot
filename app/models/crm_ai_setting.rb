# == Schema Information
#
# Table name: crm_ai_settings
#
#  id                      :bigint           not null, primary key
#  alert_threshold_percent :integer          default(80), not null
#  api_base_url            :string(2048)
#  api_key                 :text
#  api_key_hint            :string(8)
#  api_key_updated_at      :datetime
#  enabled                 :boolean          default(TRUE), not null
#  model                   :string(120)
#  monthly_budget_cents    :integer
#  provider                :string(20)
#  self_learning_checked_until :datetime
#  self_learning_enabled   :boolean          default(FALSE), not null
#  threshold_alerted_at    :datetime
#  created_at              :datetime         not null
#  updated_at              :datetime         not null
#  account_id              :bigint           not null
#
# CRM AI settings of one account. The account administrator brings the AI
# provider key (encrypted; only the last characters are ever shown) and may set
# a monthly budget with an alert. Without a key, CRM AI makes no calls; without
# a budget, calls are not limited (the cost is on the account's own key).
class CrmAiSetting < ApplicationRecord
  MAX_BUDGET_CENTS = 100_000_000
  MIN_API_KEY_LENGTH = 12
  MAX_API_KEY_LENGTH = 500
  HINT_LENGTH = 4
  BUDGET_ATTRIBUTES = %w[monthly_budget_cents alert_threshold_percent].freeze
  # Audit logs: who changed the key, the provider, the address, the budget or the
  # alert. The key itself is never audited, only its last characters.
  AUDITED_ATTRIBUTES = (BUDGET_ATTRIBUTES + %w[provider api_key_hint api_key_updated_at api_base_url]).freeze

  belongs_to :account

  encrypts :api_key

  # A first save that keeps the defaults (self-learning switch, etc.) is not logged.
  audited associated_with: :account, only: AUDITED_ATTRIBUTES.map(&:to_sym), on: %i[create update],
          unless: :created_with_defaults?

  validates :account_id, uniqueness: true
  validates :monthly_budget_cents,
            numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: MAX_BUDGET_CENTS,
                            message: ->(*) { error_text(:budget_invalid) } },
            allow_nil: true
  validates :alert_threshold_percent,
            numericality: { only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: 100,
                            message: ->(*) { error_text(:threshold_invalid) } }
  validates :provider, inclusion: { in: Crm::Ai::AccountProvider::PROVIDERS, message: ->(*) { error_text(:provider_invalid) } },
                       allow_nil: true
  validates :model, format: { with: Crm::Ai::AccountProvider::MODEL_FORMAT, message: ->(*) { error_text(:model_invalid) } }, allow_nil: true
  validates :api_key, length: { in: MIN_API_KEY_LENGTH..MAX_API_KEY_LENGTH, message: ->(*) { error_text(:api_key_invalid) } },
                      format: { without: /\s/, message: ->(*) { error_text(:api_key_invalid) } }, allow_nil: true
  validate :api_key_needs_encryption
  validate :api_key_matches_provider
  validate :api_base_url_allowed

  before_validation :normalize_choices
  before_validation :stamp_api_key

  # Saved settings of the account, or unsaved defaults (all off).
  def self.for(account)
    find_by(account_id: account.id) || new(account: account)
  end

  # "150", "150,5", "1.234,56", "1234.56" or "R$ 150,00" -> cents. Blank -> nil
  # (no budget); anything else -> :invalid.
  def self.cents_from_input(text)
    value = text.to_s.gsub(/[[:space:]]|R\$/, '')
    return if value.empty?

    if value.include?(',')
      value = value.delete('.').tr(',', '.')
    elsif value.count('.') > 1
      value = value.delete('.')
    end
    return :invalid unless value.match?(/\A\d+(\.\d{1,2})?\z/)

    (BigDecimal(value) * 100).to_i
  end

  # The account key is only saved when Active Record Encryption is configured.
  # Kept here so specs can stub it without stubbing Chatwoot.encryption_configured?,
  # which other models read once, when they are first loaded.
  def self.encryption_available?
    Chatwoot.encryption_configured?
  end

  def self.error_text(key, **)
    I18n.t("crm_ai_settings.errors.#{key}", **)
  end

  def api_key_present?
    api_key.present?
  end

  def remove_api_key
    self.api_key = nil
    self
  end

  # Changing the budget or the alert lets the alert fire again this month.
  def assign_budget(budget_cents, threshold_percent)
    self.monthly_budget_cents = budget_cents
    self.alert_threshold_percent = threshold_percent
    self.threshold_alerted_at = nil if changed.intersect?(BUDGET_ATTRIBUTES)
    self
  end

  private

  # True only right after a create (changes already applied) that kept the defaults.
  def created_with_defaults?
    saved_change_to_id? && !has_changes_to_save? && monthly_budget_cents.nil? && api_key_hint.nil? &&
      provider.nil? && api_base_url.nil? && alert_threshold_percent == self.class.column_defaults['alert_threshold_percent']
  end

  def normalize_choices
    self.provider = provider.to_s.strip.downcase.presence
    self.model = model.to_s.strip.presence
    self.api_key = api_key.to_s.strip.presence if api_key_changed?
    self.api_base_url = api_base_url.to_s.strip.delete_suffix('/').presence
  end

  # Only the last characters are kept in clear, for the screen and the audit log.
  def stamp_api_key
    return unless api_key_changed?

    self.api_key_hint = api_key&.last(HINT_LENGTH)
    self.api_key_updated_at = api_key.present? ? Time.current : nil
  end

  def api_key_needs_encryption
    return unless api_key_changed? && api_key.present?

    errors.add(:api_key, self.class.error_text(:encryption_unavailable)) unless self.class.encryption_available?
  end

  # A key belongs to one provider: switching providers needs the new key.
  def api_key_matches_provider
    return unless persisted? && api_key_present? && !api_key_changed?

    default = Crm::Ai::AccountProvider::DEFAULT_PROVIDER
    return if (provider_was || default) == (provider || default)

    errors.add(:api_key, self.class.error_text(:api_key_for_provider))
  end

  def api_base_url_allowed
    return if api_base_url.blank? || !api_base_url_changed?

    violation = Integrations::ExternalContactLookup::EndpointPolicy.violation(api_base_url)
    errors.add(:api_base_url, self.class.error_text("api_base_url_#{violation}")) if violation
  end
end
