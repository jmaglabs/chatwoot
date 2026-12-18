# The cost and the monthly limit of the AI are kept in US dollars, as the providers charge.
# The default is BRL on purpose: the previous image does not know these columns, so a row it
# saves while the images are being replaced comes marked as reais and is converted later
# (Crm::Ai::DollarConversionJob). The models of this version always save USD.
class SaveCrmAiCostsInDollars < ActiveRecord::Migration[7.1]
  COLUMNS = { crm_ai_usages: :cost_currency, crm_ai_runs: :cost_currency, crm_ai_settings: :budget_currency }.freeze
  MODELS = %w[CrmAiUsage CrmAiRun CrmAiSetting].freeze

  def up
    COLUMNS.each { |table, column| add_column table, column, :string, limit: 3, null: false, default: 'BRL' }
    reset_models
    Crm::Ai::DollarConversion.perform
  end

  def down
    reset_models
    Crm::Ai::DollarConversion.revert
    COLUMNS.each { |table, column| remove_column table, column }
    reset_models
  end

  private

  def reset_models
    MODELS.each { |name| name.constantize.reset_column_information }
  end
end
