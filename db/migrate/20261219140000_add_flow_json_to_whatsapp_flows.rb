# Copy of the pages (Flow JSON) last saved through Chatwoot, so the Flow screen
# shows its own phone preview without asking Meta, and so pages Meta refused
# (for example, with an expired token) are not lost. `flow_json_pending` stays
# true until Meta accepts that copy; publishing waits for it. Only adds columns.
class AddFlowJsonToWhatsappFlows < ActiveRecord::Migration[7.1]
  def change
    add_column :whatsapp_flows, :flow_json, :text
    add_column :whatsapp_flows, :flow_json_pending, :boolean, default: false, null: false
  end
end
