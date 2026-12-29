# The bytes of an attachment of the customer, refused by size before the download.
# reader: a class with check_size! (Crm::Ai::AudioFile, Photo or PdfFile). Raises Crm::Ai::MediaError.
class Crm::AiAgents::MediaDownload
  def self.call(attachment, reader, unreadable)
    raise Crm::Ai::MediaError, unreadable unless attachment.file.attached?

    reader.check_size!(attachment.file.blob.byte_size)
    attachment.file.blob.open(&:read)
  rescue Crm::Ai::MediaError
    raise
  rescue StandardError => e
    Rails.logger.warn("[CRM AI agents] attachment #{attachment.id} not downloaded: #{e.class}")
    raise Crm::Ai::MediaError, unreadable
  end
end
