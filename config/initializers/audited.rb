# Configurações > Auditoria: registro das alterações feitas na conta.
# Os modelos auditados declaram `audited` com associated_with: :account, e a
# lista sai de Api::V1::Accounts::AuditLogsController.
Audited.config do |config|
  # Quem fez a alteração: usuário logado no painel ou dono do token de acesso.
  config.current_user_method = :audit_actor
  # Registros antigos não são apagados automaticamente.
  config.max_audits = nil
end
