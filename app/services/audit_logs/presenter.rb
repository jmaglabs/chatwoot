# An audit as the screens read it: they write its line (helper/auditlogHelper.js).
class AuditLogs::Presenter
  def initialize(audit)
    @audit = audit
  end

  def payload
    {
      id: @audit.id,
      auditable_id: @audit.auditable_id, auditable_type: @audit.auditable_type, auditable: auditable,
      associated_id: @audit.associated_id, associated_type: @audit.associated_type,
      user_id: @audit.user_id, user_type: @audit.user_type,
      # Quem fez, quando não é um agente da conta: o painel mostra "Super Admin" (sem o nome) ou "Sistema" (sem autor).
      user_kind: @audit.user.is_a?(SuperAdmin) ? 'super_admin' : nil,
      action: @audit.action, audited_changes: @audit.audited_changes,
      remote_address: @audit.remote_address, location: [@audit.city, @audit.country].compact_blank.join(', ').presence,
      created_at: @audit.created_at.to_i
    }
  end

  private

  # O painel só precisa saber de quem é o vínculo (AccountUser); registro apagado vem nulo.
  def auditable
    record = @audit.auditable
    { id: record.id, user_id: record.try(:user_id) } if record.present?
  end
end
