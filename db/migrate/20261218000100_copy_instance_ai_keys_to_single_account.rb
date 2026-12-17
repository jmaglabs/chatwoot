# AI settings left the Super Admin: each account now keeps its own provider key.
# On an installation with a single account, this copies the keys the instance
# had saved to that account, encrypted (see Crm::Ai::InstanceKeysCopy). It never
# overwrites a key the account already saved and never prints a key. The
# instance values stay until the account is checked; a later change deletes them.
class CopyInstanceAiKeysToSingleAccount < ActiveRecord::Migration[8.0]
  def up
    say "AI keys copy: #{Crm::Ai::InstanceKeysCopy.new.perform}"
  end

  def down; end
end
