# An audit as the screens read it: they write its line (helper/auditlogHelper.js).
class AuditLogs::Presenter
  # names: shared by the audits of a page, so a name is read only once.
  def initialize(audit, names = AuditLogs::Names.new(audit.associated_id))
    @audit = audit
    @names = names
  end

  def payload
    {
      id: @audit.id,
      auditable_id: @audit.auditable_id, auditable_type: @audit.auditable_type, auditable: auditable,
      associated_id: @audit.associated_id, associated_type: @audit.associated_type,
      # user_name: nil for the system and for someone who no longer exists.
      user_id: @audit.user_id, user_type: @audit.user_type, user_name: user_name,
      action: @audit.action, audited_changes: @audit.audited_changes, names: @names.of(@audit),
      remote_address: @audit.remote_address, location: [@audit.city, @audit.country].compact_blank.join(', ').presence,
      created_at: @audit.created_at.to_i
    }
  end

  def user_name
    @audit.user&.available_name || @names.person(@audit.user_id)
  end

  private

  # O painel só precisa saber de quem é o vínculo (AccountUser); registro apagado vem nulo.
  def auditable
    record = @audit.auditable
    { id: record.id, user_id: record.try(:user_id) } if record.present?
  end
end
