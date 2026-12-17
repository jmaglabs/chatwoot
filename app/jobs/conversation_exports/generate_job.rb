# Gera o PDF de uma exportação de conversa, guarda no Active Storage, grava os
# hashes e avisa quem pediu pelo ActionCable. Um erro marca a exportação como
# falha (sem nova tentativa automática): a pessoa pode exportar de novo.
class ConversationExports::GenerateJob < ApplicationJob
  queue_as :low

  def perform(export_id)
    export = ConversationExport.find_by(id: export_id)
    return unless export&.pending?
    return module_disabled!(export) unless AccountModules.enabled?(export.account, 'conversation_pdf_export')

    export.update!(status: :processing, started_at: Time.current)
    generate(export)
    notify(export)
  rescue StandardError => e
    raise unless export

    fail_export(export, e)
  end

  private

  def generate(export)
    content = ConversationExports::Content.new(export).prepare
    pdf = ConversationExports::PdfBuilder.new(content).render
    export.file.attach(io: StringIO.new(pdf), filename: export.filename, content_type: 'application/pdf')
    now = Time.current
    export.update!(status: :completed, completed_at: now, expires_at: now + ConversationExport::RETENTION, messages_count: content.total,
                   content_sha256: content.content_sha256, file_sha256: Digest::SHA256.hexdigest(pdf), file_size: pdf.bytesize,
                   error_message: nil)
  end

  # PDF export module turned off after the request: the export fails, nothing is generated.
  def module_disabled!(export)
    export.update!(status: :failed, error_message: AccountModules::DISABLED_CODE)
    notify(export)
  end

  def fail_export(export, error)
    Rails.logger.error("Conversation export #{export.id} failed: #{error.class}: #{error.message}")
    reason = error.is_a?(ConversationExports::Content::TooManyMessages) ? 'too_many_messages' : 'generation_failed'
    export.update_columns(status: ConversationExport.statuses[:failed], error_message: reason, updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    notify(export)
  end

  def notify(export)
    token = export.user&.pubsub_token
    return if token.blank?

    ActionCableBroadcastJob.perform_later([token], 'conversation_export.updated', {
                                            account_id: export.account_id, id: export.id, status: export.status,
                                            conversation_id: export.conversation.display_id
                                          })
  end
end
