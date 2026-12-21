# The shortcut a macro can have, like a canned response: typing "/" and it in the
# reply box offers the macro. Optional, and one per account whatever its case.
class AddShortCodeToMacros < ActiveRecord::Migration[7.1]
  def change
    add_column :macros, :short_code, :string
    add_index :macros, 'account_id, lower(short_code)', unique: true, where: 'short_code IS NOT NULL',
                                                        name: 'index_macros_on_account_id_and_short_code'
  end
end
