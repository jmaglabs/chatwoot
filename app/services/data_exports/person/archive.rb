require 'zip'

# Monta o ZIP com os dados da pessoa: dados.json (tudo, para máquina),
# resumo.pdf (para leitura), anexos/ e um aviso para quem vai entregar.
#
# As conversas são lidas em lotes e escritas direto em arquivo temporário, e os
# anexos passam um por vez: conversa longa não ocupa memória. Nada fica de fora
# em silêncio: o que não entrou aparece em `not_included`, com o motivo.
class DataExports::Person::Archive # rubocop:disable Metrics/ClassLength
  BATCH_SIZE = 500
  # Soma dos anexos. Acima disso, eles são listados como "passou do limite".
  MAX_FILES_BYTES = 1.gigabyte
  # Mensagens escritas no PDF. O dados.json sempre tem todas.
  MAX_TRANSCRIPT = 3000
  CONVERSATION_FIELDS = %w[browser browser_language conversation_language initiated_at mail_subject referer source].freeze

  attr_reader :transcript, :messages_count, :files_count, :not_included

  def initialize(export)
    @export = export
    @options = export.export_options
    @contact = export.account.contacts.find(@options['contact_id'])
    @records = DataExports::Person::Records.new(@contact, include_internal: include_internal?)
    @emails = DataExports::Person::EmailIdentity.new(@contact)
    @transcript = []
    @not_included = []
    @messages_count = @files_count = @files_bytes = 0
  end

  def total
    @records.conversations.count
  end

  # Chama o bloco a cada lote com o número de conversas prontas.
  def write(path, &progress)
    @progress = progress
    Zip::OutputStream.open(path) do |zip|
      @zip = zip
      attach_call_files
      Tempfile.create(['person', '.json']) do |json|
        write_json(json)
        add_entry(t('files.data'), json)
      end
      add_text(t('files.summary'), DataExports::Person::Summary.new(self).render)
      add_text(t('files.read_me'), t(include_internal? ? 'read_me.with_internal' : 'read_me.without_internal'))
    end
  end

  def person
    @person ||= @records.person
  end

  def sections
    @sections ||= @records.sections
  end

  def truncated_transcript?
    messages_count > transcript.count { |item| item.is_a?(Hash) && item.key?(:direction) }
  end

  def account
    @export.account
  end

  def time_zone
    ActiveSupport::TimeZone[@options['time_zone'].to_s] || ActiveSupport::TimeZone['UTC']
  end

  def export_id
    @export.id
  end

  def include_internal?
    @options['include_internal'] == true
  end

  private

  def t(key, **)
    I18n.t("person_exports.#{key}", **)
  end

  def write_json(json)
    json << '{"export":' << header.to_json << ",\n\"person\":" << person.merge(photo: photo).to_json
    sections.each { |name, rows| json << ",\n\"#{name}\":" << rows.to_json }
    json << ",\n\"conversations\":["
    write_conversations(json)
    json << "],\n\"messages_in_other_conversations\":["
    write_other_messages(json)
    list_other_omissions
    json << "],\n\"not_included\":" << not_included.to_json << "}\n"
  end

  def write_other_messages(json)
    @transcript << { other_conversations: true } if transcript_room? && other_messages.exists?
    write_messages(json, other_messages)
  end

  def header
    { id: @export.id, account: account.name, requested_at: @export.created_at, generated_at: Time.current,
      include_internal: include_internal? }
  end

  def write_conversations(json)
    done = 0
    @records.conversations.includes(:inbox, :team, :assignee).find_each(batch_size: 100) do |conversation|
      json << ",\n" if done.positive?
      row = conversation_row(conversation)
      @transcript << { conversation: row } if transcript_room?
      json << row.to_json.chomp('}') << ',"messages":['
      write_messages(json, conversation_messages(conversation), done)
      json << ']}'
      done += 1
      @progress&.call(done)
    end
  end

  def conversation_row(conversation)
    { number: conversation.display_id, inbox: conversation.inbox&.name, channel: conversation.inbox&.channel_type.to_s.demodulize.underscore,
      status: conversation.status, priority: conversation.priority, created_at: conversation.created_at,
      last_activity_at: conversation.last_activity_at, agent: conversation.assignee&.available_name, team: conversation.team&.name,
      labels: conversation.label_list.to_a, custom_attributes: conversation.custom_attributes,
      additional_attributes: (conversation.additional_attributes || {}).slice(*CONVERSATION_FIELDS) }
  end

  def conversation_messages(conversation)
    messages = conversation.messages.unscope(:order)
    include_internal? ? messages : messages.where(private: false)
  end

  # Só o que a própria pessoa escreveu em conversa de outro contato (ex.: cópia de e-mail).
  def other_messages
    @other_messages ||= begin
      outside = Message.unscope(:order).where(account_id: account.id, private: false)
                       .where.not(conversation_id: @records.conversations.select(:id))
      ids = @emails.candidates(outside).find_each(batch_size: 100).filter_map do |message|
        message.id if message_row(message).author == 'person'
      end
      outside.where(id: ids)
    end
  end

  def message_row(message)
    DataExports::Person::MessageRow.new(message, @contact, @emails)
  end

  def write_messages(json, messages, done = nil)
    first = true
    messages.includes(:sender, :inbox, :reactions, attachments: { file_attachment: :blob })
            .find_in_batches(cursor: [:created_at, :id], batch_size: BATCH_SIZE) do |batch|
      batch.each do |message|
        row = message_row(message).to_h(attachment_rows(message))
        json << (first ? '' : ",\n") << row.to_json
        first = false
        @messages_count += 1
        @transcript << row if transcript_room?
      end
      @progress&.call(done) if done
    end
  end

  def transcript_room?
    @transcript.size < MAX_TRANSCRIPT
  end

  def attachment_rows(message)
    message.attachments.sort_by(&:id).map { |attachment| attachment_row(attachment, message) }
  end

  def attachment_row(attachment, message)
    row = { id: attachment.id, type: attachment.file_type, title: attachment.fallback_title.presence,
            transcription: attachment.meta&.dig('transcribed_text').presence }
    return row.merge(location(attachment), url: attachment.external_url.presence).compact unless attachment.file.attached?

    row.merge(attached_file(attachment, message)).compact
  end

  def location(attachment)
    attachment.location? ? { latitude: attachment.coordinates_lat, longitude: attachment.coordinates_long } : {}
  end

  def attached_file(attachment, message)
    blob = attachment.file.blob
    folder = message.conversation_id ? "#{t('files.conversation')}-#{display_id(message)}" : t('files.others')
    path, reason = add_blob(blob, "#{folder}/#{attachment.id}-#{safe_name(blob)}")
    not_included << { kind: 'attachment', id: attachment.id, name: blob.filename.to_s, reason: reason } if reason
    { name: blob.filename.to_s, size: blob.byte_size, file: path, reason: reason }
  end

  def display_id(message)
    @display_ids ||= {}
    @display_ids.delete(@display_ids.keys.first) if @display_ids.size > 100
    @display_ids[message.conversation_id] ||= Conversation.where(id: message.conversation_id).pick(:display_id)
  end

  def photo
    return unless @contact.avatar.attached?

    blob = @contact.avatar.blob
    path, reason = add_blob(blob, "#{t('files.photo')}-#{safe_name(blob)}")
    not_included << { kind: 'photo', name: blob.filename.to_s, reason: reason } if reason
    path
  end

  # Áudio e transcrição das ligações: o caminho no ZIP vai na linha da ligação.
  def attach_call_files
    rows = sections[:calls].index_by { |row| row[:call_number] }
    @records.captured_calls.each do |call|
      call.capture_states.each_key do |kind|
        path, reason = call_file(call, kind)
        rows[call.display_id]&.store(kind.to_sym, path) if path
        not_included << { kind: "call_#{kind}", call_number: call.display_id, created_at: call.created_at, reason: reason } if reason
      end
    end
    @records.recorded_calls.each { |call| attach_twilio_recordings(call, rows[call.display_id]) }
  end

  # Uma ligação transferida tem mais de uma parte. A que ainda não foi copiada está só na Twilio.
  def attach_twilio_recordings(call, row)
    sids = call.recording_sids
    paths = sids.each_with_index.filter_map do |sid, index|
      path, reason = twilio_recording(call, sid, sids.many? ? "-#{index + 1}" : '')
      not_included << { kind: 'call_recording', call_number: call.display_id, created_at: call.created_at, reason: reason } if reason
      path
    end
    row&.store(:recording, paths.many? ? paths : paths.first) if paths.any?
  end

  def twilio_recording(call, sid, suffix)
    copy = call.stored_recording(sid)
    return [nil, 'at_provider'] unless copy

    add_blob(copy.blob, "#{t('files.calls')}/#{call.display_id}-#{t('files.recording')}#{suffix}.mp3")
  end

  def call_file(call, kind)
    return [nil, 'not_downloaded'] unless call.capture_ready?(kind)
    return add_blob(call.recording.blob, "#{t('files.calls')}/#{call.display_id}-#{t('files.recording')}.ogg") if kind == 'recording'

    text = call_transcript(call)
    return [nil, 'unavailable'] if text.nil?

    path = "#{t('files.attachments')}/#{t('files.calls')}/#{call.display_id}-#{t('files.transcript')}.txt"
    add_text(path, text)
    @files_count += 1
    [path, nil]
  end

  # nil quando o arquivo não pôde ser lido do armazenamento.
  def call_transcript(call)
    names = { 'agent' => call.agent&.available_name.presence || t('authors.agent'), 'contact' => @contact.name.presence || t('authors.person') }
    Whatsapp::VoiceCalls::Transcript.new(call).to_text(names).presence || t('summary.no_speech')
  rescue StandardError => e
    Rails.logger.warn("Person export #{@export.id}: transcript of call #{call.id} unavailable (#{e.class})")
    nil
  end

  # Devolve [caminho no ZIP, nil] ou [nil, motivo]. Baixa antes de abrir a
  # entrada, para uma falha do armazenamento não deixar arquivo pela metade.
  def add_blob(blob, name)
    return [nil, 'over_limit'] if @files_bytes + blob.byte_size > MAX_FILES_BYTES

    path = "#{t('files.attachments')}/#{name}"
    opened = false
    blob.open do |file|
      opened = true
      add_entry(path, file, Zlib::NO_COMPRESSION)
    end
    @files_bytes += blob.byte_size
    @files_count += 1
    [path, nil]
  rescue StandardError => e
    raise if opened

    Rails.logger.warn("Person export #{@export.id}: blob #{blob.id} unavailable (#{e.class})")
    [nil, 'unavailable']
  end

  def safe_name(blob)
    base = ActiveSupport::Inflector.transliterate(blob.filename.sanitized).gsub(/[^\w.\- ]/, '_').sub(/\A\.+/, '')
    extension = File.extname(base).first(12)
    "#{File.basename(base, File.extname(base)).first(80)}#{extension}"
  end

  def add_entry(name, file, level = Zlib::DEFAULT_COMPRESSION)
    file.rewind
    @zip.put_next_entry(name, nil, nil, Zip::Entry::DEFLATED, level)
    IO.copy_stream(file, @zip)
  end

  def add_text(name, content)
    @zip.put_next_entry(name)
    @zip.write(content)
  end

  def list_other_omissions
    not_included << { kind: 'internal_notes', reason: 'not_requested' } unless include_internal?
  end
end
