# Meta only deletes draft Flows. A published or deprecated Flow deleted in
# Chatwoot stays here hidden (removed_at), so the sync does not bring it back
# and the answers already received keep their labels. Only adds a column.
class AddRemovedAtToWhatsappFlows < ActiveRecord::Migration[7.1]
  def change
    add_column :whatsapp_flows, :removed_at, :datetime
  end
end
