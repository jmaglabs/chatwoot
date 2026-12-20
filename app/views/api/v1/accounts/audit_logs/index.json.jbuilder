json.audit_logs @audit_logs do |audit|
  json.id audit.id
  json.auditable_id audit.auditable_id
  json.auditable_type audit.auditable_type
  # O painel só precisa saber de quem é o vínculo (AccountUser); registro apagado vem nulo.
  json.auditable audit.auditable.present? ? { id: audit.auditable.id, user_id: audit.auditable.try(:user_id) } : nil
  json.associated_id audit.associated_id
  json.associated_type audit.associated_type
  json.user_id audit.user_id
  json.user_type audit.user_type
  # Quem fez, quando não é um agente da conta: o painel mostra "Super Admin" (sem o nome) ou "Sistema" (sem autor).
  json.user_kind audit.user.is_a?(SuperAdmin) ? 'super_admin' : nil
  json.action audit.action
  json.audited_changes audit.audited_changes
  json.remote_address audit.remote_address
  json.location [audit.city, audit.country].compact_blank.join(', ').presence
  json.created_at audit.created_at.to_i
end
json.current_page @current_page
json.per_page @per_page
json.total_entries @total_entries
