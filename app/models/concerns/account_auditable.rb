# Configurações > Auditoria: a própria conta entra no registro (nome, idioma,
# domínio etc.) e recebe os registros dos modelos auditados.
module AccountAuditable
  extend ActiveSupport::Concern

  # bots_read_private_notes tem o seu próprio registro.
  UNTOLD_OPTIONS = %w[bots_read_private_notes onboarding_step].freeze

  included do
    # Só campos de configuração visíveis ao administrador; settings e limites ficam de fora.
    audited associated_with: :itself, only: %i[name locale domain support_email auto_resolve_duration status]
    has_associated_audits
    after_update :audit_bots_read_private_notes, if: :saved_change_to_bots_read_private_notes?
    after_update :audit_options, if: -> { saved_change_to_settings? || saved_change_to_custom_attributes? }
  end

  # Robôs externos (MCP e webhook de robô) leem notas privadas? Ligado quando
  # nunca foi definido, para manter o comportamento de antes.
  def bots_can_read_private_notes?
    bots_read_private_notes != false
  end

  private

  # As outras opções da conta: só o nome de cada uma que mudou, quando foi uma pessoa.
  def audit_options
    author = AuditLogs::Recorder.person
    fields = [saved_change_to_settings, saved_change_to_custom_attributes].compact.flat_map do |before, after|
      (before.to_h.keys | after.to_h.keys).reject { |key| before.to_h[key] == after.to_h[key] }
    end
    fields = fields.uniq - UNTOLD_OPTIONS
    AuditLogs::Recorder.activity(self, author, action: 'update', changes: { 'fields' => fields }) if author && fields.any?
  end

  # A opção mora em `settings` (fora do `audited only:`): registra só ela,
  # com o autor e o IP da requisição (Audited.store).
  def audit_bots_read_private_notes
    before, after = saved_change_to_bots_read_private_notes
    return if (before != false) == (after != false)

    audits.create!(action: 'update', associated: self,
                   audited_changes: { 'bots_read_private_notes' => [before != false, after != false] })
  end
end
