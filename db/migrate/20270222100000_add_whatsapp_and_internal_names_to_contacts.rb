# Two more names for a contact, besides the name the team keeps for them:
# - whatsapp_name: the name the person set on their own WhatsApp profile, kept up to date
#   by each received message and never edited in the dashboard;
# - internal_name: how the team identifies the contact (code, nickname), shown only to agents.
# Both start empty: the current name stays as it is.
class AddWhatsappAndInternalNamesToContacts < ActiveRecord::Migration[7.1]
  def change
    add_column :contacts, :whatsapp_name, :string
    add_column :contacts, :internal_name, :string
  end
end
