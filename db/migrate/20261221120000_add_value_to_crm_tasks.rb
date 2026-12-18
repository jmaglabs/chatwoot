# Optional sale value of a funnel card (Valor, R$), kept in cents. Used by the
# CRM goals (Metas) to sum what each seller won. Only adds columns.
class AddValueToCrmTasks < ActiveRecord::Migration[7.1]
  def change
    add_column :crm_tasks, :value_cents, :bigint
    add_column :crm_tasks, :currency, :string, limit: 3, default: 'BRL', null: false
  end
end
