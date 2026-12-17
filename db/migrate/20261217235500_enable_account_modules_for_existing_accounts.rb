# Turns the fork modules (features.yml entries with `module: true`, see
# AccountModules) on for every existing account, so nothing disappears when
# the per-account switch ships. New accounts get them from
# ACCOUNT_LEVEL_FEATURE_DEFAULTS (ConfigLoader adds the new entries after
# db:migrate). Safe to run again; `down` keeps the accounts as they are.
class EnableAccountModulesForExistingAccounts < ActiveRecord::Migration[7.2]
  disable_ddl_transaction!

  MODULES = %w[
    agent_bots ai_agents crm_funnels crm_leads crm_ads whatsapp_calls whatsapp_flows
    conversation_pdf_export support_cases crm_followups new_reports
  ].freeze

  def up
    MODULES.each do |name|
      flag = :"feature_#{name}"
      Account.public_send(:"not_#{flag}").in_batches(of: 1000) do |batch|
        # FlagShihTzu keeps the other flags; a bulk update skips per-account validations and callbacks.
        batch.update_all(Account.set_flag_sql(flag, true)) # rubocop:disable Rails/SkipsModelValidations
      end
    end
  end

  def down
    # Keep the account modules as they are.
  end
end
