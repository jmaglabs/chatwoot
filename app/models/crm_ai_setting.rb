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
# CRM AI settings of one account. AI stays off until an administrator turns it
# on and sets a monthly budget (no budget = no calls). Blank provider/model use
# the Super Admin choice.
class CrmAiSetting < ApplicationRecord
  MAX_BUDGET_CENTS = 100_000_000

  belongs_to :account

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

  def self.error_text(key)
    I18n.t("crm_ai_settings.errors.#{key}")
  end

  private

  def normalize_choices
    self.provider = provider.to_s.strip.downcase.presence
    self.model = model.to_s.strip.presence
  end
end
