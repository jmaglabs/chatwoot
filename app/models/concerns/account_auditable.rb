# Configurações > Auditoria: a própria conta entra no registro (nome, idioma,
# domínio etc.) e recebe os registros dos modelos auditados.
module AccountAuditable
  extend ActiveSupport::Concern

  included do
    # Só campos de configuração visíveis ao administrador; settings e limites ficam de fora.
    audited associated_with: :itself, only: %i[name locale domain support_email auto_resolve_duration status]
    has_associated_audits
  end
end
