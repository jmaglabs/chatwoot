# == Schema Information
#
# Table name: crm_ai_settings
#
#  id                      :bigint           not null, primary key
#  alert_threshold_percent :integer          default(80), not null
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
# CRM AI settings of one account. AI makes no calls until the platform
# administrator (Super Admin) sets a monthly budget (no budget = no calls).
# Blank provider/model use the Super Admin choice.
class CrmAiSetting < ApplicationRecord
  MAX_BUDGET_CENTS = 100_000_000
  # Set only in Super Admin; the account API refuses to change them.
  BUDGET_ATTRIBUTES = %w[monthly_budget_cents alert_threshold_percent].freeze

  belongs_to :account

  # Settings > Audit logs: who changed the budget or the alert, and when. A first
  # save from the account side (self-learning, etc.) keeps the defaults and is not logged.
  audited associated_with: :account, only: BUDGET_ATTRIBUTES.map(&:to_sym), on: %i[create update],
          unless: :created_with_default_budget?

  validates :account_id, uniqueness: true
  validates :monthly_budget_cents,
            numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: MAX_BUDGET_CENTS,
                            message: ->(*) { error_text(:budget_invalid) } },
            allow_nil: true
  validates :alert_threshold_percent,
            numericality: { only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: 100,
                            message: ->(*) { error_text(:threshold_invalid) } }
  validates :provider, inclusion: { in: ->(_) { SupportTriage::Provider::PROVIDERS.keys }, message: ->(*) { error_text(:provider_invalid) } },
                       allow_nil: true
  validates :model, format: { with: SupportTriage::Provider::MODEL_FORMAT, message: ->(*) { error_text(:model_invalid) } }, allow_nil: true

  before_validation :normalize_choices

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

  def self.error_text(key)
    I18n.t("crm_ai_settings.errors.#{key}")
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
  def created_with_default_budget?
    saved_change_to_id? && !has_changes_to_save? && monthly_budget_cents.nil? &&
      alert_threshold_percent == self.class.column_defaults['alert_threshold_percent']
  end

  def normalize_choices
    self.provider = provider.to_s.strip.downcase.presence
    self.model = model.to_s.strip.presence
  end
end
