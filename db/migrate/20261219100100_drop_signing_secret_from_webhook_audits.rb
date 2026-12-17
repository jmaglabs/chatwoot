# The secret pasted for OpenBot webhooks went into the account audit (Settings > Audit logs) as a plain value.
# The model no longer audits it; this removes the values already recorded. Only those two keys change.
class DropSigningSecretFromWebhookAudits < ActiveRecord::Migration[8.0]
  def up
    execute(<<~SQL.squish)
      UPDATE audits
      SET audited_changes = audited_changes - 'signing_secret' - 'remove_signing_secret'
      WHERE auditable_type = 'Webhook'
        AND (audited_changes ? 'signing_secret' OR audited_changes ? 'remove_signing_secret')
    SQL
  end

  def down; end
end
