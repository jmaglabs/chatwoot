# Turns the new account resources (Super Admin > account > Recursos, see
# AccountModules) on for every existing account, so no channel, provider or
# screen disappears when the per-account switches ship. Core flags that became
# resources (channel_email, reports, ...) keep their current value. New accounts
# get everything from ACCOUNT_LEVEL_FEATURE_DEFAULTS (ConfigLoader adds the new
# entries after db:migrate). Safe to run again; `down` keeps the accounts as they are.
class EnableAccountResourcesForExistingAccounts < ActiveRecord::Migration[7.2]
  disable_ddl_transaction!

  RESOURCES = %w[
    channel_whatsapp_cloud channel_whatsapp_waha channel_whatsapp_embedded webmail channel_telegram
    channel_line channel_sms channel_api channel_twilio whatsapp_outbound_calls crm_campaigns
    inbox_hub external_contact_lookup
  ].freeze

  def up
    RESOURCES.each do |name|
      flag = :"feature_#{name}"
      Account.public_send(:"not_#{flag}").in_batches(of: 1000) do |batch|
        # FlagShihTzu keeps the other flags; a bulk update skips per-account validations and callbacks.
        batch.update_all(Account.set_flag_sql(flag, true)) # rubocop:disable Rails/SkipsModelValidations
      end
    end
  end

  def down
    # Keep the account resources as they are.
  end
end
