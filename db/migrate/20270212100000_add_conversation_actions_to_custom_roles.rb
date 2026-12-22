# The roles created before these permissions existed could answer, pass on and change every
# conversation they open. They keep it, now as permissions the account can take away.
class AddConversationActionsToCustomRoles < ActiveRecord::Migration[7.1]
  AGENT_ACCESS = %w[conversation_reply conversation_assign conversation_update].freeze

  ROLES = Class.new(ApplicationRecord) { self.table_name = :custom_roles }

  def up
    ROLES.find_each { |role| role.update!(permissions: role.permissions | AGENT_ACCESS) }
  end

  def down
    ROLES.find_each { |role| role.update!(permissions: role.permissions - AGENT_ACCESS) }
  end
end
