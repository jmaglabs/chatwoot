# The files a chatbot sends with its messages: a photo, a video, an audio or a
# document. They stay attached to the chatbot (CrmChatbot#files) and a message
# block keeps only `{ "blob_id", "file_type", "name" }`.
#
# The limits are the ones of WhatsApp, so the same file goes out in every inbox.
module Crm::Chatbots::Media
  NAME_MAX = 255
  CONTENT_TYPES = {
    'image' => %w[image/jpeg image/png],
    'video' => %w[video/mp4],
    'audio' => %w[audio/aac audio/mp4 audio/mpeg audio/amr audio/ogg],
    'file' => %w[application/pdf text/plain text/csv application/msword application/vnd.ms-excel application/vnd.ms-powerpoint
                 application/vnd.openxmlformats-officedocument.wordprocessingml.document
                 application/vnd.openxmlformats-officedocument.spreadsheetml.sheet
                 application/vnd.openxmlformats-officedocument.presentationml.presentation]
  }.freeze
  FILE_TYPES = CONTENT_TYPES.keys.freeze
  MAX_BYTES = { 'image' => 5.megabytes, 'video' => 16.megabytes, 'audio' => 16.megabytes, 'file' => 16.megabytes }.freeze

  # A file that cannot be used: `message` says why, in the current language.
  class Invalid < StandardError; end

  class << self
    def file_type(content_type)
      FILE_TYPES.find { |type| CONTENT_TYPES[type].include?(content_type.to_s) }
    end

    # upload: an ActionDispatch::Http::UploadedFile. Returns the blob, attached to the chatbot.
    def attach!(chatbot, upload)
      content_type = checked_type(upload)
      blob = ActiveStorage::Blob.create_and_upload!(io: upload.tempfile, filename: upload.original_filename.to_s.last(NAME_MAX),
                                                    content_type: content_type, identify: false)
      chatbot.files.attach(blob)
      blob
    end

    # The real type of the file (not its name), when it is one the chatbot can send.
    def checked_type(upload)
      raise Invalid, I18n.t('crm_chatbots.media.missing') unless upload.respond_to?(:tempfile) && upload.size.positive?

      content_type = Marcel::MimeType.for(upload.tempfile, name: upload.original_filename, declared_type: upload.content_type)
      type = file_type(content_type)
      raise Invalid, I18n.t('crm_chatbots.media.type') if type.nil?
      raise Invalid, I18n.t('crm_chatbots.media.size', max: MAX_BYTES[type] / 1.megabyte) if upload.size > MAX_BYTES[type]

      content_type
    end

    # The file of a block, while it is still attached to the chatbot.
    def blob(chatbot, blob_id)
      return if chatbot.nil? || !blob_id.is_a?(Integer)

      chatbot.files.blobs.find_by(id: blob_id)
    end

    # What a message block keeps.
    def to_block(blob)
      { 'blob_id' => blob.id, 'file_type' => file_type(blob.content_type), 'name' => blob.filename.to_s }
    end
  end
end
