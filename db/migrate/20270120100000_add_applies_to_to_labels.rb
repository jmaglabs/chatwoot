# Lets an administrator say where a label is used: on contacts, on
# conversations or on both. Every label that already exists keeps working
# everywhere (0 = both), so nothing changes until someone picks another use.
# Additive only: a new column with a default, nothing is removed.
class AddAppliesToToLabels < ActiveRecord::Migration[8.0]
  def change
    add_column :labels, :applies_to, :integer, default: 0, null: false
  end
end
