# AI settings left the Super Admin: each account now keeps its own provider key.
# This copies the keys the instance had saved to account 1 (the account created
# with the installation), encrypted (see Crm::Ai::InstanceKeysCopy). Other
# accounts set their own key. It never
# overwrites a key the account already saved and never prints a key. The
# instance values stay until the account is checked; a later change deletes them.
class CopyInstanceAiKeysToFirstAccount < ActiveRecord::Migration[8.0]
  def up
    say "AI keys copy: #{Crm::Ai::InstanceKeysCopy.new.perform}"
  end

  def down; end
end
