# Cases now live in the Central de alertas next to the AI handoffs, with the
# same tabs: "Novos" (nobody took the case), "Atendendo" (someone took it) and
# "Histórico" (resolved). Only adds columns: existing cases stay as they are and
# show up as new until someone takes or resolves them.
class AddAcknowledgedToSupportCases < ActiveRecord::Migration[7.1]
  def change
    add_reference :support_cases, :acknowledged_by, foreign_key: { to_table: :users, on_delete: :nullify }
    add_column :support_cases, :acknowledged_at, :datetime
  end
end
