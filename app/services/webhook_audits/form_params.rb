# Multipart forms (e-mail, media) are kept as their parsed fields; files only by name, type and size.
module WebhookAudits::FormParams
  MAX_FIELD_LENGTH = 20_000

  def self.body(params, content_type:, size: nil)
    data = WebhookAudits::Content.filter(serializable(params))
    text = JSON.generate(data)
    limit = WebhookAudits::Content::MAX_BODY_BYTES
    { 'content_type' => content_type, 'size' => size || text.bytesize, 'text' => text.byteslice(0, limit).scrub(''),
      'truncated' => text.bytesize > limit }.compact
  end

  def self.serializable(value)
    return uploaded_file(value) if value.respond_to?(:original_filename)
    return serializable(value.to_unsafe_h) if value.is_a?(ActionController::Parameters)
    return value.to_h { |key, item| [key.to_s, serializable(item)] } if value.is_a?(Hash)
    return value.map { |item| serializable(item) } if value.is_a?(Array)

    scalar(value)
  end

  def self.scalar(value)
    return value unless value.is_a?(String)

    value.dup.force_encoding(Encoding::UTF_8).scrub('?').first(MAX_FIELD_LENGTH)
  end

  def self.uploaded_file(file)
    { 'filename' => file.original_filename, 'content_type' => file.content_type, 'size' => file.size }
  end
end
