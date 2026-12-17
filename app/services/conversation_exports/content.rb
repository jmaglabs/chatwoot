# Junta tudo o que vai no PDF da conversa (cabeçalho, mensagens e anexos) e
# calcula o SHA-256 do conteúdo. O hash é feito sobre um JSON canônico com os
# mesmos dados que o PDF mostra, em UTC, na ordem das mensagens.
class ConversationExports::Content
  class TooManyMessages < StandardError; end

  # Miniaturas no PDF: acima disso, as imagens ficam só listadas.
  MAX_THUMBNAILS = 300
  THUMBNAIL_BOX = 480
  # Sem processador de imagem, só usa o arquivo original até esse tamanho.
  RAW_IMAGE_LIMIT = 3.megabytes
  RAW_IMAGE_TYPES = %w[image/png image/jpeg image/jpg].freeze

  Entry = Struct.new(:message, :author_role, :author_name, :attachments, keyword_init: true)
  AttachmentInfo = Struct.new(:id, :filename, :content_type, :byte_size, :sha256, :external_url, :file_type, :thumbnail,
                              :unavailable, keyword_init: true)

  attr_reader :export, :conversation, :entries, :content_sha256

  def initialize(export)
    @export = export
    @conversation = export.conversation
    @thumbnails = 0
  end

  def build
    messages = load_messages
    @entries = messages.map { |message| entry_for(message) }
    @content_sha256 = Digest::SHA256.hexdigest(JSON.generate(canonical))
    self
  end

  def contact
    conversation.contact
  end

  def inbox
    conversation.inbox
  end

  def channel_label
    channel = inbox.channel_type.to_s.demodulize
    label = I18n.t("conversation_exports.pdf.channels.#{channel.underscore}", default: channel)
    provider = inbox.channel.try(:provider)
    provider.present? ? "#{label} (#{provider})" : label
  end

  def counts
    @counts ||= entries.each_with_object(Hash.new(0)) do |entry, acc|
      acc[entry.message.private? ? 'private' : entry.author_role] += 1
    end
  end

  # Nome exibido no chat e, se for diferente, o nome completo do cadastro.
  def user_label(user)
    return if user.blank?

    shown = user.available_name
    user.name.present? && user.name != shown ? "#{shown} (#{user.name})" : shown
  end

  def first_at
    entries.first&.message&.created_at
  end

  def last_at
    entries.last&.message&.created_at
  end

  private

  def load_messages
    scope = conversation.messages.reorder(:created_at, :id)
    scope = scope.where(private: false) unless export.include_private?
    scope = scope.where(created_at: export.since..) if export.since
    scope = scope.where(created_at: ..export.until_time) if export.until_time
    raise TooManyMessages if scope.count > ConversationExport::MAX_MESSAGES

    scope.includes(:sender, attachments: { file_attachment: :blob }).to_a
  end

  def entry_for(message)
    role, name = author_for(message)
    Entry.new(message: message, author_role: role, author_name: name,
              attachments: message.attachments.sort_by(&:id).map { |attachment| attachment_info(attachment) })
  end

  def author_for(message)
    return ['system', nil] if message.activity?

    sender = message.sender
    case message.sender_type
    when 'Contact' then ['customer', customer_name(sender)]
    when 'User' then ['agent', user_label(sender)]
    when 'AgentBot', 'Captain::Assistant' then [bot_role(sender), sender&.name]
    else unknown_author(message)
    end
  end

  def customer_name(sender)
    sender&.name.presence || contact&.name
  end

  def unknown_author(message)
    message.incoming? ? ['customer', contact&.name] : ['system', nil]
  end

  # Agentes de IA do CRM e assistentes de IA aparecem como "IA"; outros robôs, como "Robô".
  def bot_role(sender)
    sender.is_a?(AgentBot) && !sender.crm_ai_agent? ? 'bot' : 'ai'
  end

  def attachment_info(attachment)
    info = AttachmentInfo.new(id: attachment.id, file_type: attachment.file_type, external_url: attachment.external_url.presence)
    return info.tap { |i| i.filename = attachment.fallback_title } unless attachment.file.attached?

    blob = attachment.file.blob
    info.filename = blob.filename.to_s
    info.content_type = blob.content_type
    info.byte_size = blob.byte_size
    read_blob(blob, info, attachment.image?)
    info
  end

  def read_blob(blob, info, image)
    blob.open do |file|
      info.sha256 = Digest::SHA256.file(file.path).hexdigest
      info.thumbnail = thumbnail_for(file, blob) if image && @thumbnails < MAX_THUMBNAILS
      @thumbnails += 1 if info.thumbnail
    end
  rescue StandardError => e
    Rails.logger.warn("Conversation export #{export.id}: attachment blob #{blob.id} unavailable (#{e.class})")
    info.unavailable = true
  end

  def thumbnail_for(file, blob)
    # JPEG has no transparency: flatten on white, or transparent areas turn black.
    processed = ImageProcessing::Vips.source(file.path).resize_to_limit(THUMBNAIL_BOX, THUMBNAIL_BOX)
                                     .custom { |image| image.has_alpha? ? image.flatten(background: [255] * (image.bands - 1)) : image }
                                     .convert('jpg').saver(quality: 75).call
    File.binread(processed.path).tap { processed.close! }
  rescue StandardError, LoadError
    return unless RAW_IMAGE_TYPES.include?(blob.content_type) && blob.byte_size <= RAW_IMAGE_LIMIT

    File.binread(file.path)
  end

  def canonical
    canonical_header.merge(messages: entries.map { |entry| canonical_message(entry) })
  end

  def canonical_header
    {
      export_id: export.id, requested_at: utc(export.created_at),
      account: conversation.account.slice(:id, :name),
      inbox: inbox.slice(:id, :name, :channel_type),
      conversation: conversation.slice(:display_id, :status).merge(created_at: utc(conversation.created_at)),
      contact: contact&.slice(:id, :name, :phone_number, :email),
      options: export.options.slice('include_private', 'since', 'until', 'time_zone'),
      exported_by: export.user&.slice(:id, :name, :email)
    }
  end

  def canonical_message(entry)
    message = entry.message
    attrs = message.content_attributes || {}
    {
      id: message.id, created_at: utc(message.created_at), message_type: message.message_type, private: message.private,
      author_role: entry.author_role, author_name: entry.author_name, content: message.content,
      status: message.status, external_error: attrs['external_error'], deleted: truthy?(attrs['deleted']),
      edited: truthy?(attrs['is_edited']), previous_content: attrs['previous_content'], referral: attrs['referral'],
      attachments: entry.attachments.map { |a| a.to_h.except(:thumbnail, :file_type) }
    }
  end

  def truthy?(value)
    ActiveModel::Type::Boolean.new.cast(value) == true
  end

  def utc(time)
    time&.utc&.iso8601(3)
  end
end
