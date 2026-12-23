# Checks that every file of an import batch is in the current storage (our S3 in production): one
# question per file to the storage. Counts by origin (the export or the old Chatwoot install) and lists,
# by attachment id only, what is not there.
class InboxHistoryImport::FilesCheck
  def initialize(account:, batch:, require_remote: Rails.env.production?)
    @account = account
    @batch = batch.to_s
    @require_remote = require_remote
  end

  def perform
    result = { 'servico' => service.name.to_s, 'anexos' => 0, 'no_armazenamento' => 0, 'arquivos_distintos' => 0,
               'por_origem' => Hash.new(0), 'sem_arquivo' => [], 'outro_servico' => [], 'objeto_ausente' => [] }
    blobs = Set.new
    attachments.find_each { |attachment| check(attachment, result, blobs) }
    result['arquivos_distintos'] = blobs.size
    result['avisos_de_anexo_indisponivel'] = unavailable_notices
    result['confere'] = result['anexos'] == result['no_armazenamento'] && (!@require_remote || remote?)
    result
  end

  private

  def check(attachment, result, blobs)
    result['anexos'] += 1
    result['por_origem'][attachment.meta&.dig('import_origin') || InboxHistoryImport::AttachmentImporter::ORIGIN_EXPORT] += 1
    blob = attachment.file.blob
    problem = problem(blob)
    return result[problem] << attachment.id if problem

    result['no_armazenamento'] += 1
    blobs << blob.id
  end

  def problem(blob)
    return 'sem_arquivo' if blob.nil?
    return 'outro_servico' if blob.service_name.to_s != service.name.to_s

    'objeto_ausente' unless blob.service.exist?(blob.key)
  end

  # Disk storage keeps files on one machine: in production the files must be in the bucket.
  # By name: production with S3 never loads the disk service class.
  def remote?
    service.class.name != 'ActiveStorage::Service::DiskService'
  end

  def service
    ActiveStorage::Blob.service
  end

  def attachments
    Attachment.where(message_id: messages.select(:id)).includes(file_attachment: :blob)
  end

  def unavailable_notices
    messages.where("additional_attributes -> 'import' ? 'unavailable_attachments'")
            .sum(Arel.sql("jsonb_array_length(additional_attributes -> 'import' -> 'unavailable_attachments')"))
  end

  def messages
    Message.unscoped.where(account_id: @account.id)
           .where("additional_attributes -> 'import' ->> 'source' = ? AND additional_attributes -> 'import' ->> 'batch' = ?",
                  InboxHistoryImport::SOURCE, @batch)
  end
end
