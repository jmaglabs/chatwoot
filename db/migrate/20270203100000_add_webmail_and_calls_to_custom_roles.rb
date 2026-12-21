# The roles created before the Webmail and call permissions existed had the Agent
# access in these areas. They keep it, now as permissions the account can take away.
class AddWebmailAndCallsToCustomRoles < ActiveRecord::Migration[7.1]
  AGENT_ACCESS = %w[webmail_view call_view call_make call_recording].freeze

  ROLES = Class.new(ApplicationRecord) { self.table_name = :custom_roles }

  def up
    ROLES.find_each { |role| role.update!(permissions: role.permissions | AGENT_ACCESS) }
  end

  def down
    ROLES.find_each { |role| role.update!(permissions: role.permissions - AGENT_ACCESS) }
  end
end
