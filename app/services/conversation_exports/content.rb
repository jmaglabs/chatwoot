# Junta o que vai no PDF da conversa e calcula o SHA-256 do conteúdo.
#
# Duas passadas: `prepare` lê só colunas leves para contar o que vai sair no
# PDF (sem notas privadas, se não foram pedidas) e fixa o último ID; depois
# `each_entry` percorre as mesmas mensagens em ordem crescente de data, em
# lotes, sem guardar todas na memória. O hash é feito sobre JSON Lines
# canônicos (cabeçalho e uma linha por mensagem), em UTC, na ordem do PDF.
class ConversationExports::Content # rubocop:disable Metrics/ClassLength
  class TooManyMessages < StandardError; end
  # As mensagens mudaram entre as duas passadas (ex.: conversa apagada).
  class ContentChanged < StandardError; end

  BATCH_SIZE = 500
  # Miniaturas no PDF: acima disso, as imagens ficam só listadas.
  MAX_THUMBNAILS = 300
  THUMBNAIL_BOX = 640
  # Sem processador de imagem, só usa o arquivo original até esse tamanho.
  RAW_IMAGE_LIMIT = 3.megabytes
  RAW_IMAGE_TYPES = %w[image/png image/jpeg image/jpg].freeze

  Entry = Struct.new(:position, :message, :author_role, :author_name, :kind, :attachments, keyword_init: true)
  AttachmentInfo = Struct.new(:id, :filename, :content_type, :byte_size, :sha256, :url, :external_url, :file_type, :thumbnail,
                              :unavailable, :fallback_title, :coordinates, keyword_init: true)

  attr_reader :export, :conversation, :total, :counts, :first_at, :last_at, :content_sha256

  def initialize(export)
    @export = export
    @conversation = export.conversation
    @thumbnails = 0
  end

  def prepare
    raise TooManyMessages if scope.limit(ConversationExport::MAX_MESSAGES + 1).count > ConversationExport::MAX_MESSAGES

    rows = scope.pluck(:id, :created_at, :message_type, :private, :sender_type, :sender_id)
    @max_id = rows.map(&:first).max
    @total = rows.size
    @first_at, @last_at = rows.map(&:second).minmax
    @counts = count_roles(rows)
    self
  end

  def each_entry
    digest = Digest::SHA256.new
    digest << JSON.generate(canonical_header) << "\n"
    position = 0
    snapshot_scope.includes(:sender, attachments: { file_attachment: :blob })
                  .find_each(cursor: [:created_at, :id], batch_size: BATCH_SIZE) do |message|
      position += 1
      entry = entry_for(message, position)
      digest << JSON.generate(canonical_message(entry)) << "\n"
      yield entry
    end
    raise ContentChanged if position != total

    @content_sha256 = digest.hexdigest
  end

  def contact
    conversation.contact
  end

  def contact_source_id
    conversation.contact_inbox&.source_id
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

  # Nome exibido no chat e, se for diferente, o nome completo do cadastro.
  def user_label(user)
    return if user.blank?

    shown = user.available_name
    user.name.present? && user.name != shown ? "#{shown} (#{user.name})" : shown
  end

  private

  def scope
    scope = conversation.messages.unscope(:order)
    scope = scope.where(private: false) unless export.include_private?
    scope = scope.where(created_at: export.since..) if export.since
    scope = scope.where(created_at: ..export.until_time) if export.until_time
    scope
  end

  # Mesmas mensagens da 1ª passada: nada que chegou depois entra no PDF.
  def snapshot_scope
    @max_id ? scope.where(id: ..@max_id) : scope.none
  end

  def count_roles(rows)
    bots = AgentBot.where(id: rows.select { |row| row[4] == 'AgentBot' }.map(&:last).uniq).index_by(&:id)
    rows.each_with_object(Hash.new(0)) do |(_, _, message_type, private, sender_type, sender_id), acc|
      acc[private ? 'private' : role_for(message_type, sender_type, bots[sender_id])] += 1
    end
  end

  def role_for(message_type, sender_type, sender)
    return 'system' if message_type.to_s == 'activity'

    case sender_type
    when 'Contact' then 'customer'
    when 'User' then 'agent'
    when 'AgentBot', 'Captain::Assistant' then bot_role(sender_type, sender)
    else message_type.to_s == 'incoming' ? 'customer' : 'system'
    end
  end

  # Agentes de IA do CRM e assistentes de IA aparecem como "IA"; outros robôs, como "Robô".
  def bot_role(sender_type, sender)
    sender_type == 'AgentBot' && !sender&.crm_ai_agent? ? 'bot' : 'ai'
  end

  def entry_for(message, position)
    role = role_for(message.message_type, message.sender_type, message.sender)
    attachments = message.attachments.sort_by(&:id).map { |attachment| attachment_info(attachment) }
    Entry.new(position: position, message: message, author_role: role, author_name: author_name(message, role),
              kind: kind_for(message, attachments), attachments: attachments)
  end

  def author_name(message, role)
    sender = message.sender
    case role
    when 'customer' then customer_name(message, sender)
    when 'agent' then user_label(sender)
    when 'bot', 'ai' then sender&.name
    end
  end

  def customer_name(message, sender)
    name = sender.name.presence if message.sender_type == 'Contact' && sender
    name || contact&.name
  end

  # Tipo da mensagem: modelo do WhatsApp, tipo do anexo ou tipo do conteúdo.
  def kind_for(message, attachments)
    return 'template' if template_name(message) || message.template?

    types = attachments.map(&:file_type).uniq
    return types.first.to_s if types.one?
    return 'mixed' if types.many?

    message.content_type.to_s
  end

  def template_name(message)
    params = message.additional_attributes&.dig('template_params')
    params.is_a?(Hash) ? params['name'].presence || '-' : nil
  end

  def attachment_info(attachment)
    info = AttachmentInfo.new(id: attachment.id, file_type: attachment.file_type, external_url: attachment.external_url.presence,
                              fallback_title: attachment.fallback_title.presence, coordinates: coordinates(attachment))
    return info.tap { |i| i.filename = attachment.fallback_title } unless attachment.file.attached?

    blob = attachment.file.blob
    info.url = attachment_url(attachment)
    fill_blob(info, blob)
    read_blob(blob, info, attachment.image?)
    info
  end

  def fill_blob(info, blob)
    info.filename = blob.filename.to_s
    info.content_type = blob.content_type
    info.byte_size = blob.byte_size
  end

  def coordinates(attachment)
    return unless attachment.location?

    [attachment.coordinates_lat, attachment.coordinates_long]
  end

  def attachment_url(attachment)
    attachment.file_url.presence
  rescue StandardError
    nil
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

  def canonical_header
    {
      export_id: export.id, requested_at: utc(export.created_at),
      account: conversation.account.slice(:id, :name),
      inbox: inbox.slice(:id, :name, :channel_type),
      conversation: conversation.slice(:display_id, :status).merge(created_at: utc(conversation.created_at)),
      contact: contact_snapshot,
      options: export.options.slice('include_private', 'since', 'until', 'time_zone'),
      exported_by: export.user&.slice(:id, :name, :email),
      total_messages: total
    }
  end

  def contact_snapshot
    contact&.slice(:id, :name, :phone_number, :email)&.merge(source_id: contact_source_id)
  end

  def canonical_message(entry)
    message = entry.message
    {
      position: entry.position, id: message.id, source_id: message.source_id, created_at: utc(message.created_at),
      message_type: message.message_type, kind: entry.kind, private: message.private,
      author_role: entry.author_role, author_name: entry.author_name, content: message.content, status: message.status,
      template: template_name(message), attachments: entry.attachments.map { |a| a.to_h.except(:thumbnail) }
    }.merge(canonical_flags(message.content_attributes || {}))
  end

  def canonical_flags(attrs)
    {
      external_error: attrs['external_error'], deleted: truthy?(attrs['deleted']), edited: truthy?(attrs['is_edited']),
      previous_content: attrs['previous_content'], referral: attrs['referral']
    }
  end

  def truthy?(value)
    ActiveModel::Type::Boolean.new.cast(value) == true
  end

  def utc(time)
    time&.utc&.iso8601(3)
  end
end
