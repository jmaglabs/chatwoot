# Copies one attachment of an imported message into the usual storage (Active Storage: S3 in production).
# The source opens the file (renewing a short signed link when it expires). A file the export no longer
# has can come from the old Chatwoot install (LegacyChatwoot): it is copied the same way, so no imported
# attachment points to the old bucket. Running twice does not duplicate: each attachment keeps its
# original id in meta['import_external_id']. The same file sent in several messages (same arquivo_id, or
# the same old blob) is downloaded once and its stored copy is reused.
class InboxHistoryImport::AttachmentImporter
  ORIGIN_EXPORT = 'exportacao'.freeze
  ORIGIN_LEGACY = 'chatwoot_antigo'.freeze

  def initialize(source:, account_id:, legacy: nil, logger: Rails.logger)
    @source = source
    @account_id = account_id
    @legacy = legacy
    @logger = logger
  end

  # :imported, :reused (file already stored by an earlier attachment), :skipped (already there),
  # :unavailable (the source no longer has the file) or :failed.
  # From the export when it has the file; otherwise from the old install when attachment[:legacy] is set.
  def import(message, attachment, kind)
    return :skipped if imported_ids(message).include?(attachment[:external_id])

    legacy_file = attachment[:available] ? nil : attachment[:legacy]
    meta = meta_for(attachment, legacy_file)
    blob = stored_blob(meta['import_file_id'])
    return attach_blob(message, attachment, kind, blob, meta) if blob

    open_file(attachment, legacy_file) { |io, content_type, filename| store(message, attachment, kind, meta, io, content_type, filename) }
    :imported
  rescue InboxHistoryImport::AttachmentUnavailable
    :unavailable
  rescue InboxHistoryImport::SourceRefused
    raise # the whole run stops: see Sources::Api::REFUSED
  rescue StandardError => e
    # Ids and error class only: no content, names or links go to the log.
    @logger.warn("[inbox_history_import] anexo #{attachment[:external_id]} da mensagem #{message.id} falhou: #{e.class}")
    :failed
  end

  private

  def store(message, attachment, kind, meta, io, content_type, filename) # rubocop:disable Metrics/ParameterLists
    record = build(message, attachment, kind, content_type, meta)
    record.file.attach(io: io, filename: filename.presence || attachment[:filename].presence || "anexo-#{attachment[:external_id]}",
                       content_type: content_type.presence || attachment[:content_type])
    record.save!
  end

  def open_file(attachment, legacy_file, &)
    return @source.open_attachment(attachment, &) unless legacy_file
    raise ArgumentError, 'Chatwoot antigo não configurado' unless @legacy

    @legacy.open(legacy_file, &)
  end

  def meta_for(attachment, legacy_file)
    unless legacy_file
      return { 'import_external_id' => attachment[:external_id], 'import_file_id' => attachment[:file_id],
               'import_origin' => ORIGIN_EXPORT }.compact
    end

    { 'import_external_id' => attachment[:external_id], 'import_file_id' => "chatwoot-blob:#{legacy_file.blob_id}",
      'import_origin' => ORIGIN_LEGACY, 'legacy_attachment_id' => legacy_file.attachment_id }
  end

  def build(message, attachment, kind, content_type, meta)
    message.attachments.new(
      account_id: message.account_id,
      file_type: InboxHistoryImport::RecordMapper.file_type(attachment.merge(content_type: content_type.presence || attachment[:content_type]), kind),
      meta: meta
    )
  end

  def attach_blob(message, attachment, kind, blob, meta)
    record = build(message, attachment, kind, blob.content_type, meta)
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
