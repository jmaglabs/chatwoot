# rubocop:disable Metrics/ClassLength, Metrics/MethodLength, Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity, Metrics/ParameterLists, Rails/SkipsModelValidations
# Imports the history of one phone number of an external inbox into one Chatwoot inbox.
#
# Safety rules (docs/inbox-history-import.md):
# - Nothing goes out: conversations and messages are written with insert_all, so no model callback runs
#   (no WhatsApp send, webhook, automation, AI agent, CSAT or notification).
# - Idempotent: each conversation keeps its original id in `identifier`, each message in
#   additional_attributes['import']['external_id'] (external_source_ids is a JSON string column, not
#   searchable); a message whose WhatsApp id (wamid) is already in the inbox is not written again.
#   Running twice writes nothing the second time.
# - Every written record carries additional_attributes['import'] with the batch, so it can be undone
#   (InboxHistoryImport::Rollback).
# - The log has ids and counts only, never texts, names or phone numbers of customers.
class InboxHistoryImport::Importer
  OPEN_AS = %w[resolved keep].freeze
  # AI_BLOCK: 'none' (default) keeps imported contacts as any other contact; 'created' marks "Bloquear IA"
  # on the contacts the import creates. Contacts that already existed are never changed.
  AI_BLOCK = %w[none created].freeze
  # INVALID_PHONE: 'skip' (default) leaves out a conversation whose contact has no valid phone; 'import' brings it
  # with a contact without phone, in the blacklist (ContactBlacklist: nothing is ever sent to it, by hand, automation,
  # AI, CSAT or call) and a private note saying so. No phone is ever made up.
  INVALID_PHONE = %w[skip import].freeze
  INVALID_PHONE_NOTE = 'Contato sem telefone válido na origem (identificador original: %<phone>s). ' \
                       'Responder por aqui não chega ao cliente: o contato está na blacklist e nada é enviado a ele.'.freeze
  INVALID_PHONE_REASON = 'Histórico importado sem telefone válido na origem: nada pode ser enviado a este contato.'.freeze
  UNMATCHED_ASSIGNEE_NOTE = 'Histórico importado. Atendente no sistema de origem: %<name>s (sem usuário correspondente nesta conta).'.freeze
  UNAVAILABLE_ATTACHMENT = '[Anexo não disponível no histórico importado: %<name>s]'.freeze
  # The original id of an imported message, searchable in SQL.
  EXTERNAL_ID_SQL = "additional_attributes -> 'import' ->> 'external_id'".freeze
  STAT_KEYS = %i[
    conversations_seen conversations_revisited conversations_created conversations_merged conversations_unchanged
    conversations_failed conversations_skipped_invalid_phone conversations_invalid_phone_imported invalid_phone_notes_created
    contacts_blacklisted open_in_source contacts_created contacts_reused
    messages_created messages_skipped messages_left_out notes_created activities_created assignee_notes_created
    attachments_imported attachments_reused attachments_skipped attachments_unavailable attachments_failed labels_added
    legacy_attachments_imported legacy_attachments_reused legacy_attachments_skipped legacy_attachments_unavailable
    legacy_attachments_failed legacy_attachments_not_found contacts_ai_blocked
  ].freeze
  # Counted inside the write transaction: put back when it rolls back, so the counts match the database.
  TRANSACTION_STATS = %i[
    conversations_created conversations_merged conversations_unchanged messages_created messages_skipped notes_created
    activities_created assignee_notes_created labels_added invalid_phone_notes_created contacts_blacklisted
  ].freeze
  # What the source read, counted once per message id, to compare with GET /totais (same names).
  SOURCE_KEYS = %w[mensagens notas eventos anexos anexos_indisponiveis].freeze

  attr_reader :stats, :unmatched_agents

  # legacy: an InboxHistoryImport::LegacyChatwoot, to recover from the old install the files the export no longer has.
  # only: ids of the source conversations to import again (others are passed over); nil imports all, a list with
  # no id is refused (so a filter typed wrong never turns into importing everything or nothing).
  def initialize(account:, inbox:, source:, batch:, dry_run: false, limit: nil, open_as: 'resolved', legacy: nil, ai_block: 'none',
                 only: nil, invalid_phone: 'skip', logger: Rails.logger)
    raise ArgumentError, 'a caixa não é desta conta' unless inbox.account_id == account.id
    raise ArgumentError, "open_as deve ser #{OPEN_AS.join(' ou ')}" unless OPEN_AS.include?(open_as.to_s)
    raise ArgumentError, "ai_block deve ser #{AI_BLOCK.join(' ou ')}" unless AI_BLOCK.include?(ai_block.to_s)
    raise ArgumentError, "invalid_phone deve ser #{INVALID_PHONE.join(' ou ')}" unless INVALID_PHONE.include?(invalid_phone.to_s)
    raise ArgumentError, 'batch obrigatório (letras, números, - e _)' unless batch.to_s.match?(/\A[\w-]{3,64}\z/)
    raise ArgumentError, 'only sem nenhum id de conversa' if !only.nil? && Array(only).map { |id| id.to_s.strip }.all?(&:blank?)

    @account = account
    @inbox = inbox
    @source = source
    @batch = batch.to_s
    @dry_run = dry_run
    @limit = limit&.to_i
    @only = only && Set.new(Array(only).map { |id| id.to_s.strip }.compact_blank)
    @open_as = open_as.to_s
    @ai_block = ai_block.to_s
    @invalid_phone = invalid_phone.to_s
    @logger = logger
    @stats = STAT_KEYS.index_with(0)
    @unmatched_agents = Set.new
    @seen = Set.new
    @read = SOURCE_KEYS.index_with(0)
    @read_ids = Set.new
    @handled_ids = Set.new
    @legacy = legacy
    @legacy_checked = Set.new
    @contacts = InboxHistoryImport::ContactResolver.new(account: account, inbox: inbox, batch: @batch, dry_run: dry_run)
    @attachments = InboxHistoryImport::AttachmentImporter.new(source: source, account_id: account.id, legacy: legacy, logger: logger)
  end

  def perform
    check_phone_number!
    @source.each_conversation do |raw|
      # The API lists by last activity, so a conversation that got new messages comes back later:
      # importing it again only adds what is missing.
      id = raw.to_h.stringify_keys['id'].to_s
      next if @only&.exclude?(id)

      if @seen.include?(id)
        @stats[:conversations_revisited] += 1
      else
        break if @limit && @seen.size >= @limit

        @seen << id
        @stats[:conversations_seen] += 1
      end
      import_conversation(raw)
    end
    log("fim: #{@stats.to_json}")
    @stats
  end

  # Source totals against what was read, and read against what was written, already there or left out
  # (a message of a failed conversation is in none of these, so the check shows it).
  # The totals are counted when the import starts: an inbox still in use can grow during the run.
  def reconciliation(totals)
    totals = totals.to_h.stringify_keys
    {
      'origem_x_lido' => SOURCE_KEYS.index_with { |key| { 'origem' => totals[key], 'lido' => @read[key] } },
      'lido_x_tratado' => { 'mensagens_lidas' => @read['mensagens'], 'gravadas_puladas_ou_fora' => @handled_ids.size,
                            'confere' => @handled_ids.size == @read['mensagens'] }
    }
  end

  # Files stored (or already there) by origin: the export itself or the old Chatwoot install.
  def attachments_by_origin
    stored = %w[imported reused skipped]
    {
      InboxHistoryImport::AttachmentImporter::ORIGIN_EXPORT => stored.sum { |result| @stats[:"attachments_#{result}"] },
      InboxHistoryImport::AttachmentImporter::ORIGIN_LEGACY => stored.sum { |result| @stats[:"legacy_attachments_#{result}"] }
    }
  end

  private

  def check_phone_number!
    expected = @source.phone_number.to_s.gsub(/\D/, '')
    inbox_phone = @inbox.channel.try(:phone_number).to_s.gsub(/\D/, '')
    return if expected.present? && expected == inbox_phone

    raise ArgumentError, 'o número da exportação não é o número desta caixa'
  end

  def import_conversation(raw)
    data = InboxHistoryImport::RecordMapper.conversation(raw)
    messages = @source.messages(data[:external_id]).map { |item| InboxHistoryImport::RecordMapper.message(item) }
    messages.sort_by! { |message| [message[:created_at], message[:external_id]] }
    count_read(messages)
    without_phone = without_phone?(data)
    return skip_invalid_phone(data, messages) if without_phone && @invalid_phone == 'skip'

    @stats[:open_in_source] += 1 if data[:status] != :resolved
    @stats[:conversations_invalid_phone_imported] += 1 if without_phone
    match_legacy_files(messages) if @legacy

    contact = without_phone ? @contacts.resolve_without_phone(data[:contact], data[:external_id]) : @contacts.resolve(data[:contact])
    @stats[contact.created ? :contacts_created : :contacts_reused] += 1
    block_ai(contact) if contact.created && @ai_block == 'created'
    if @dry_run
      count_dry_run(data, messages, contact.contact, without_phone: without_phone)
    else
      write(data, messages, contact, without_phone: without_phone)
    end
    mark_handled(messages)
  rescue ArgumentError, ActiveRecord::ActiveRecordError => e
    @stats[:conversations_failed] += 1
    log("conversa #{raw.to_h.stringify_keys['id']} falhou: #{e.class}: #{e.message.truncate(120)}", :warn)
  end

  # The source says the phone is not valid, or it is not a phone at all. With INVALID_PHONE=skip only the first
  # case is left out (the second fails, as before).
  def without_phone?(data)
    return !data.dig(:contact, :phone_valid) if @invalid_phone == 'skip'

    !data.dig(:contact, :phone_valid) || InboxHistoryImport::ContactResolver.e164(data.dig(:contact, :phone)).nil?
  end

  # Without a valid phone there is no WhatsApp contact to join: left out and reported by id.
  def skip_invalid_phone(data, messages)
    @stats[:conversations_skipped_invalid_phone] += 1
    @stats[:messages_left_out] += messages.size
    mark_handled(messages)
    log("conversa #{data[:external_id]} sem telefone válido: fora da importação", :warn)
  end

  def write(data, messages, contact, without_phone:)
    conversation, new_messages = in_transaction do
      conversation = existing_conversation(data, messages, contact.contact)
      track_conversation(conversation, messages)
      referral = conversation ? nil : data[:referral]
      conversation ||= insert_conversation(data, messages, contact)
      mark_without_phone(conversation, data, contact.contact) if without_phone
      pending = pending_messages(conversation, messages)
      insert_messages(conversation, pending, contact.contact, referral)
      @stats[:messages_skipped] += messages.size - pending.size
      add_labels(conversation, data[:labels])
      [conversation, pending]
    end
    refresh_activity(conversation) if new_messages.any?
    import_attachments(conversation, messages)
  end

  # A conversation listed again brings its old messages again: each message id counts once.
  def count_read(messages)
    messages.each do |message|
      next unless @read_ids.add?(message[:external_id])

      @read['mensagens'] += 1
      @read['notas'] += 1 if message[:private]
      @read['eventos'] += 1 if message[:direction] == :activity
      @read['anexos'] += 1 if message[:attachments].any? { |attachment| attachment[:available] }
      @read['anexos_indisponiveis'] += 1 if message[:attachments].any? { |attachment| !attachment[:available] }
    end
  end

  def mark_handled(messages)
    messages.each { |message| @handled_ids << message[:external_id] }
  end

  def in_transaction(&)
    before = @stats.slice(*TRANSACTION_STATS)
    ActiveRecord::Base.transaction(&)
  rescue StandardError
    @stats.merge!(before)
    raise
  end

  def track_conversation(conversation, messages)
    return if conversation.nil?

    @stats[pending_messages(conversation, messages).any? ? :conversations_merged : :conversations_unchanged] += 1
  end

  def count_dry_run(data, messages, contact, without_phone:)
    conversation = contact && existing_conversation(data, messages, contact)
    if without_phone
      @stats[:contacts_blacklisted] += 1 unless contact && ContactBlacklist.blocked?(contact)
      @stats[:invalid_phone_notes_created] += 1 unless conversation && invalid_phone_note?(conversation, data)
    end
    pending = conversation ? pending_messages(conversation, messages) : messages
    key = if conversation.nil? then :conversations_created
          elsif pending.any? then :conversations_merged
          else
            :conversations_unchanged
          end
    @stats[key] += 1
    @stats[:messages_created] += pending.size
    @stats[:messages_skipped] += messages.size - pending.size
    @stats[:notes_created] += pending.count { |message| message[:private] }
    @stats[:activities_created] += pending.count { |message| message[:direction] == :activity }
    attachments = pending.flat_map { |message| message[:attachments] }
    @stats[:attachments_imported] += attachments.count { |attachment| attachment[:available] }
    @stats[:legacy_attachments_imported] += attachments.count { |attachment| !attachment[:available] && attachment[:legacy] }
    @stats[:attachments_unavailable] += attachments.count { |attachment| missing?(attachment) }
    @stats[:labels_added] += (data[:labels] - (conversation&.label_list || [])).size
    return unless conversation.nil?

    note_unmatched_assignee(data)
    @stats[:assignee_notes_created] += 1 if data[:assignee].present? && !find_agent(data[:assignee])
  end

  # The contact goes into the blacklist before anything else can touch the conversation, and the team reads why in
  # a private note at the start of it. Both only once (a run again finds them).
  def mark_without_phone(conversation, data, contact)
    unless ContactBlacklist.blocked?(contact)
      ContactBlacklist.add!(contact, reason: INVALID_PHONE_REASON)
      @stats[:contacts_blacklisted] += 1
    end
    return if invalid_phone_note?(conversation, data)

    at = conversation.created_at
    note = {
      account_id: @account.id, inbox_id: @inbox.id, conversation_id: conversation.id,
      message_type: Message.message_types[:outgoing], content_type: Message.content_types[:text], private: true,
      content: format(INVALID_PHONE_NOTE, phone: data.dig(:contact, :phone).presence || 'vazio'),
      status: Message.statuses[:sent], external_source_ids: { 'inbox_history_import' => invalid_phone_note_id(data) },
      content_attributes: {}, additional_attributes: { 'import' => marker(invalid_phone_note_id(data)) },
      created_at: at, updated_at: at
    }
    Message.insert_all!([note])
    @stats[:invalid_phone_notes_created] += 1
  end

  def invalid_phone_note?(conversation, data)
    Message.unscoped.where(conversation_id: conversation.id).exists?(["#{EXTERNAL_ID_SQL} = ?", invalid_phone_note_id(data)])
  end

  def invalid_phone_note_id(data)
    "telefone_invalido:#{data[:external_id]}"
  end

  # Without callbacks: no event or release job runs for history (a new contact has no AI conversation to release).
  # Undoing the batch removes the block with the contact (foreign key cascade).
  def block_ai(contact)
    @stats[:contacts_ai_blocked] += 1
    return if @dry_run

    CrmContactAiBlock.insert_all( # rubocop:disable Rails/SkipsModelValidations
      [{ account_id: @account.id, contact_id: contact.contact.id, created_at: Time.current, updated_at: Time.current }],
      unique_by: %i[account_id contact_id]
    )
  end

  # A file the export no longer has, of a message that came from the old Chatwoot install: the same
  # file of the old message (same name; else the same position when both have the same number of
  # files; else the only one left).
  def match_legacy_files(messages)
    messages.each do |message|
      missing = message[:attachments].reject { |attachment| attachment[:available] }
      next if missing.empty?

      files = message[:origin] ? @legacy.files_for(message[:origin]) : []
      pair_legacy_files(message[:attachments], missing, files) if files.any?
      missing.each do |attachment|
        @stats[:legacy_attachments_not_found] += 1 if attachment[:legacy].nil? && @legacy_checked.add?(attachment[:external_id])
      end
    end
  end

  def pair_legacy_files(all, missing, files)
    free = files.dup
    missing.each do |attachment|
      file = attachment[:filename].present? && free.find { |item| item.filename == attachment[:filename] }
      attachment[:legacy] = free.delete(file) if file
    end
    if files.size == all.size
      all.each_with_index do |attachment, index|
        attachment[:legacy] = free.delete(files[index]) if missing.include?(attachment) && attachment[:legacy].nil? && free.include?(files[index])
      end
    end
    left = missing.select { |attachment| attachment[:legacy].nil? }
    left.first[:legacy] = free.first if left.size == 1 && free.size == 1
  end

  # Not in the export and not recoverable from the old install.
  def missing?(attachment)
    !attachment[:available] && attachment[:legacy].nil?
  end

  # The conversation imported before, or the live conversation of the same contact that already has
  # one of these WhatsApp messages (history and live messages end up together, without repeats).
  def existing_conversation(data, messages, contact)
    imported = @inbox.conversations.find_by(identifier: identifier(data[:external_id]))
    return imported if imported || contact.nil?

    wamids = messages.filter_map { |message| message[:wamid] }
    return if wamids.empty?

    conversation_id = Message.unscoped.where(inbox_id: @inbox.id, source_id: wamids)
                             .joins(:conversation).where(conversations: { contact_id: contact.id }).pick(:conversation_id)
    conversation_id && Conversation.find(conversation_id)
  end

  def pending_messages(conversation, messages)
    ids = messages.pluck(:external_id)
    imported = Message.unscoped.where(conversation_id: conversation.id)
                      .where("#{EXTERNAL_ID_SQL} IN (?)", ids).pluck(Arel.sql(EXTERNAL_ID_SQL)).to_set
    wamids = messages.filter_map { |message| message[:wamid] }
    live = wamids.empty? ? Set.new : Message.unscoped.where(inbox_id: @inbox.id, source_id: wamids).pluck(:source_id).to_set
    messages.reject { |message| imported.include?(message[:external_id]) || (message[:wamid] && live.include?(message[:wamid])) }
  end

  def insert_conversation(data, messages, contact)
    first_at = [data[:created_at], messages.first&.dig(:created_at)].compact.min || Time.current
    last_at = messages.last&.dig(:created_at) || data[:last_activity_at] || first_at
    assignee = find_agent(data[:assignee])
    attrs = {
      account_id: @account.id, inbox_id: @inbox.id, contact_id: contact.contact.id, contact_inbox_id: contact.contact_inbox.id,
      status: Conversation.statuses[conversation_status(data)], assignee_id: assignee&.id, identifier: identifier(data[:external_id]),
      created_at: first_at, updated_at: Time.current, last_activity_at: last_at,
      agent_last_seen_at: Time.current, assignee_last_seen_at: assignee && Time.current, contact_last_seen_at: last_at,
      status_changed_at: data[:resolved_at] || last_at, first_reply_created_at: first_reply_at(messages),
      additional_attributes: { 'import' => conversation_marker(data) },
      custom_attributes: {}
    }
    id = Conversation.insert_all!([attrs], returning: %w[id]).rows.first.first
    @stats[:conversations_created] += 1
    Conversation.find(id).tap { |conversation| insert_assignee_note(conversation, data, assignee, first_at) }
  end

  def conversation_marker(data)
    marker(data[:external_id]).merge(
      'original_status' => data[:original_status], 'origem_chatwoot' => data[:origin],
      'created_at_guessed' => (true if data[:created_at_guessed])
    ).compact
  end

  def conversation_status(data)
    return :resolved if @open_as == 'resolved'

    data[:status]
  end

  def first_reply_at(messages)
    messages.find { |message| message[:direction] == :outgoing && !message[:private] && message[:author_type] == 'atendente' }&.dig(:created_at)
  end

  # referral: the ad of a new conversation, when none of its messages carries it.
  def insert_messages(conversation, messages, contact, referral)
    return if messages.empty?

    rows = messages.map { |message| message_row(conversation, message, contact) }
    add_conversation_referral(rows, referral) unless messages.any? { |message| message[:referral] }
    rows.each_slice(500) { |slice| Message.insert_all!(slice) }
    link_replies(conversation, messages)
    @stats[:messages_created] += messages.size
    @stats[:notes_created] += messages.count { |message| message[:private] }
    @stats[:activities_created] += messages.count { |message| message[:direction] == :activity }
  end

  def message_row(conversation, message, contact)
    sender = message_sender(message, contact)
    {
      account_id: @account.id, inbox_id: @inbox.id, conversation_id: conversation.id,
      message_type: Message.message_types[message[:direction]], content_type: Message.content_types[:text],
      content: message_content(message), private: message[:private], status: Message.statuses[message[:delivery]],
      source_id: message[:wamid], sender_type: sender&.class&.name, sender_id: sender&.id,
      external_source_ids: { 'inbox_history_import' => message[:external_id] },
      content_attributes: { 'referral' => message[:referral] }.compact,
      additional_attributes: message_additional_attributes(message, sender),
      created_at: message[:created_at], updated_at: message[:created_at]
    }
  end

  def message_content(message, missing = message[:attachments].select { |attachment| missing?(attachment) })
    return message[:content] if message[:content].present?
    return message[:template][:text] if message.dig(:template, :text).present?

    return if missing.empty? || missing.size < message[:attachments].size

    format(UNAVAILABLE_ATTACHMENT, name: missing.map { |attachment| attachment[:filename] || message[:kind] }.join(', '))
  end

  def message_additional_attributes(message, sender)
    import = marker(message[:external_id])
    import['author_name'] = message.dig(:author, :name) if message[:direction] == :outgoing && sender.nil? && message[:author]
    import['kind'] = message[:kind] unless message[:kind] == 'texto'
    import['origem_chatwoot'] = message[:origin] if message[:origin]
    unavailable = unavailable_list(message[:attachments].select { |attachment| missing?(attachment) })
    import['unavailable_attachments'] = unavailable if unavailable.any?
    attrs = { 'import' => import }
    template = message[:template]
    if template
      attrs['template_params'] =
        { 'name' => template[:name], 'language' => template[:language], 'processed_params' => template[:params] }.compact
    end
    attrs
  end

  def unavailable_list(attachments)
    attachments.map { |item| { 'name' => item[:filename], 'reason' => item[:reason] }.compact }
  end

  def message_sender(message, contact)
    return contact if message[:direction] == :incoming
    return if message[:direction] == :activity

    find_agent(message[:author])
  end

  # The ad of the conversation goes on its first customer message, where the ad card reads it.
  def add_conversation_referral(rows, referral)
    first_incoming = rows.find { |row| row[:message_type] == Message.message_types[:incoming] }
    first_incoming[:content_attributes]['referral'] = referral if referral && first_incoming
  end

  def link_replies(conversation, messages)
    messages.select { |message| message[:reply_to] }.each do |message|
      target = conversation_message_id(conversation, message[:reply_to])
      next unless target

      Message.unscoped.where(conversation_id: conversation.id)
             .where("#{EXTERNAL_ID_SQL} = ?", message[:external_id])
             .find_each { |record| record.update_columns(content_attributes: record.content_attributes.merge('in_reply_to' => target)) }
    end
  end

  def conversation_message_id(conversation, reference)
    scope = Message.unscoped.where(conversation_id: conversation.id)
    (reference[:id] && scope.where("#{EXTERNAL_ID_SQL} = ?", reference[:id]).pick(:id)) ||
      (reference[:wamid] && scope.where(source_id: reference[:wamid]).pick(:id))
  end

  def insert_assignee_note(conversation, data, assignee, at)
    return if assignee || data[:assignee].blank?

    note_unmatched_assignee(data)
    name = data.dig(:assignee, :name) || data.dig(:assignee, :email)
    Message.insert_all!([{
                          account_id: @account.id, inbox_id: @inbox.id, conversation_id: conversation.id,
                          message_type: Message.message_types[:outgoing], content_type: Message.content_types[:text], private: true,
                          content: format(UNMATCHED_ASSIGNEE_NOTE, name: name),
                          status: Message.statuses[:sent], external_source_ids: { 'inbox_history_import' => "atendente:#{data[:external_id]}" },
                          content_attributes: {}, additional_attributes: { 'import' => marker("atendente:#{data[:external_id]}") },
                          created_at: at, updated_at: at
                        }])
    @stats[:assignee_notes_created] += 1
  end

  def note_unmatched_assignee(data)
    return if data[:assignee].blank? || find_agent(data[:assignee])

    @unmatched_agents << (data.dig(:assignee, :name) || data.dig(:assignee, :email))
  end

  def add_labels(conversation, titles)
    return if titles.blank?

    titles.each { |title| Label.find_or_create_by!(account_id: @account.id, title: title) }
    missing = titles - conversation.label_list
    return if missing.empty?

    tags = missing.map { |title| ActsAsTaggableOn::Tag.find_or_create_with_like_by_name(title) }
    ActsAsTaggableOn::Tagging.insert_all!(tags.map do |tag|
      { tag_id: tag.id, taggable_type: 'Conversation', taggable_id: conversation.id, context: 'labels', created_at: Time.current }
    end)
    Conversation.where(id: conversation.id).update_all(cached_label_list: (conversation.label_list + missing).join(', '))
    @stats[:labels_added] += missing.size
  end

  def refresh_activity(conversation)
    messages = Message.unscoped.where(conversation_id: conversation.id)
    last_at = messages.maximum(:created_at)
    last_public = messages.where(private: false, message_type: [0, 1]).maximum(:created_at)
    Conversation.where(id: conversation.id).where('last_activity_at IS NULL OR last_activity_at < ?', last_at).update_all(last_activity_at: last_at)
    Conversation.advance_last_message_at(conversation.id, last_public) if last_public
  end

  def import_attachments(conversation, messages)
    messages.each do |message|
      next if message[:attachments].empty?

      # Only messages written by the import: a live message (same wamid) already has its own files.
      record = Message.unscoped.where(conversation_id: conversation.id)
                      .find_by("#{EXTERNAL_ID_SQL} = ?", message[:external_id])
      next unless record

      message[:attachments].each do |attachment|
        result = missing?(attachment) ? :unavailable : @attachments.import(record, attachment, message[:kind])
        prefix = attachment[:available] || attachment[:legacy].nil? ? 'attachments' : 'legacy_attachments'
        @stats[:"#{prefix}_#{result}"] += 1
      end
      refresh_unavailable(record, message) if @legacy && !message[:attachments].all? { |attachment| attachment[:available] }
    end
  end

  # After the old install was asked: the notice of the message lists only the files still missing (a file
  # recovered later leaves the list; one that could not be copied enters it).
  def refresh_unavailable(record, message)
    stored = record.attachments.reload.filter_map { |item| item.meta&.dig('import_external_id') }.to_set
    missing = message[:attachments].reject { |attachment| attachment[:available] || stored.include?(attachment[:external_id]) }
    import = (record.additional_attributes || {}).fetch('import', {}).dup
    list = unavailable_list(missing)
    list.any? ? import['unavailable_attachments'] = list : import.delete('unavailable_attachments')
    changes = {}
    changes[:additional_attributes] = record.additional_attributes.merge('import' => import) if import != record.additional_attributes['import']
    content = message_content(message, missing)
    changes[:content] = content if content != record.content
    record.update_columns(changes) if changes.any?
  end

  def find_agent(person)
    return if person.blank?

    @agents ||= {}
    key = [person[:email], person[:name]]
    return @agents[key] if @agents.key?(key)

    users = @account.users
    @agents[key] = (person[:email] && users.find_by('LOWER(users.email) = ?', person[:email])) ||
                   (person[:name] && unique_by_name(users, person[:name]))
  end

  def unique_by_name(users, name)
    matches = users.where('LOWER(users.name) = ?', name.downcase).limit(2).to_a
    matches.first if matches.size == 1
  end

  def identifier(external_id)
    "#{InboxHistoryImport::SOURCE}:#{external_id}"
  end

  def marker(external_id)
    { 'source' => InboxHistoryImport::SOURCE, 'external_id' => external_id, 'batch' => @batch }
  end

  def log(text, level = :info)
    @logger.public_send(level, "[inbox_history_import] lote #{@batch}: #{text}")
  end
end
# rubocop:enable Metrics/ClassLength, Metrics/MethodLength, Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity, Metrics/ParameterLists, Rails/SkipsModelValidations
