# The bytes of an attachment of the customer, refused by size before the download.
# reader: a class with check_size! (Crm::Ai::AudioFile, Photo, PdfFile or VideoFile). Raises Crm::Ai::MediaError.
class Crm::AiAgents::MediaDownload
  def self.call(attachment, reader, unreadable)
    with_file(attachment, reader, unreadable) { |path| File.binread(path) }
  end

  # The same, as a temporary file that is erased when the block ends.
  def self.with_file(attachment, reader, unreadable)
    raise Crm::Ai::MediaError, unreadable unless attachment.file.attached?

    reader.check_size!(attachment.file.blob.byte_size)
    attachment.file.blob.open { |file| yield file.path }
  rescue Crm::Ai::MediaError
    raise
  rescue StandardError => e
    Rails.logger.warn("[CRM AI agents] attachment #{attachment.id} not downloaded: #{e.class}")
    raise Crm::Ai::MediaError, unreadable
  end
end
