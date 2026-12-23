# Copies one attachment of an imported message into the usual storage (Active Storage: S3 in production).
# The source opens the file (renewing a short signed link when it expires). Running twice does not
# duplicate: each attachment keeps its original id in meta['import_external_id']. The same file sent in
# several messages (same arquivo_id) is downloaded once and its stored copy is reused.
class InboxHistoryImport::AttachmentImporter
  def initialize(source:, account_id:, logger: Rails.logger)
    @source = source
    @account_id = account_id
    @logger = logger
  end

  # :imported, :reused (file already stored by an earlier attachment), :skipped (already there),
  # :unavailable (the source no longer has the file) or :failed.
  def import(message, attachment, kind)
    return :skipped if imported_ids(message).include?(attachment[:external_id])

    blob = stored_blob(attachment[:file_id])
    return attach_blob(message, attachment, kind, blob) if blob

    @source.open_attachment(attachment) do |io, content_type, filename|
      record = build(message, attachment, kind, content_type)
      record.file.attach(io: io, filename: filename.presence || attachment[:filename].presence || "anexo-#{attachment[:external_id]}",
                         content_type: content_type.presence || attachment[:content_type])
      record.save!
    end
    :imported
  rescue InboxHistoryImport::AttachmentUnavailable
    :unavailable
  rescue StandardError => e
    # Ids and error class only: no content, names or links go to the log.
    @logger.warn("[inbox_history_import] anexo #{attachment[:external_id]} da mensagem #{message.id} falhou: #{e.class}")
    :failed
  end

  private

  def build(message, attachment, kind, content_type)
    message.attachments.new(
      account_id: message.account_id,
      file_type: InboxHistoryImport::RecordMapper.file_type(attachment.merge(content_type: content_type.presence || attachment[:content_type]), kind),
      meta: { 'import_external_id' => attachment[:external_id], 'import_file_id' => attachment[:file_id] }.compact
    )
  end

  def attach_blob(message, attachment, kind, blob)
    record = build(message, attachment, kind, blob.content_type)
    record.file.attach(blob)
    record.save!
    :reused
  end

  def stored_blob(file_id)
    return if file_id.blank?

    Attachment.where(account_id: @account_id).where("meta ->> 'import_file_id' = ?", file_id)
              .order(:id).detect { |item| item.file.attached? }&.file&.blob
  end

  def imported_ids(message)
    message.attachments.reload.filter_map { |item| item.meta&.dig('import_external_id') }
  end
end
