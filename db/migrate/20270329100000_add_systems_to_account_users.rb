# The systems each person of the account has (AccountSystems). Everyone who is already there keeps
# all of them; an administrator takes them away one by one.
class AddSystemsToAccountUsers < ActiveRecord::Migration[7.1]
  def change
    add_column :account_users, :systems, :string, array: true, default: %w[chat social], null: false
  end
end
