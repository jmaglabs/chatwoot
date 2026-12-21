# Saudação e ausência of an inbox, like WhatsApp Business: away now, away
# periods, the away message, the greeting again after some days without talk
# and whether the AI tells the customer instead of the automatic message.
# See InboxAutoReplies.
class AddAutoReplySettingsToInboxes < ActiveRecord::Migration[7.1]
  def change
    add_column :inboxes, :auto_reply_settings, :jsonb, default: {}, null: false
  end
end
