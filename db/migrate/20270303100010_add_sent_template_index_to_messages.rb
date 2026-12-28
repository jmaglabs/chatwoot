class AddSentTemplateIndexToMessages < ActiveRecord::Migration[7.1]
  disable_ddl_transaction!

  # Finds the few messages people sent from a WhatsApp template without reading the whole table
  # (Whatsapp::Templates::UsageCounter, which puts the most used templates first in the picker).
  def change
    add_index :messages, :account_id,
              where: "sender_type = 'User' AND (additional_attributes -> 'template_params') IS NOT NULL",
              name: 'index_messages_on_account_sent_templates',
              algorithm: :concurrently,
              if_not_exists: true
  end
end
