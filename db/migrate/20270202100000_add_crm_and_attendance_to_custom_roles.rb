# The roles created before the CRM and Atendimento permissions existed had the
# Agent access in these areas. They keep it, now as permissions the account can take away.
class AddCrmAndAttendanceToCustomRoles < ActiveRecord::Migration[7.1]
  AGENT_ACCESS = %w[attendance_view crm_view crm_edit crm_delete].freeze

  ROLES = Class.new(ApplicationRecord) { self.table_name = :custom_roles }

  def up
    ROLES.find_each { |role| role.update!(permissions: role.permissions | AGENT_ACCESS) }
  end

  def down
    ROLES.find_each { |role| role.update!(permissions: role.permissions - AGENT_ACCESS) }
  end
end
