# Any webhook can carry a signing secret pasted by the user. The OpenBot format already worked that way,
# so its webhooks are marked as signed and keep receiving the same body and headers.
class AddCustomSecretToWebhooks < ActiveRecord::Migration[8.0]
  def up
    add_column :webhooks, :custom_secret, :boolean, default: false, null: false
    execute('UPDATE webhooks SET custom_secret = TRUE WHERE payload_format = 1')
  end

  def down
    remove_column :webhooks, :custom_secret
  end
end
