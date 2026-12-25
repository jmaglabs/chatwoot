# Makes the conversations an agent had not read in the source show as unread here too, so nothing that waits
# for an answer gets lost after the move. The import marks every conversation as seen when it copies it.
#
# The source lists, per number, the conversations with unread customer messages (conversa_id, nao_lidas,
# primeira_nao_lida_id), through GET /nao_lidas or a file (Sources::UnreadFile). Chatwoot counts as unread the
# incoming messages created after agent_last_seen_at, so that time goes to just before the first unread
# message. A conversation resolved or snoozed here opens again, so an agent sees it in the open list.
#
# Left as it is, and listed:
# - falta_copiar: the first unread message is not here yet (it came after the copy): import again, then sync;
# - respondidas_aqui: an agent already answered here after the first unread message (the source does not know);
# - lidas_aqui: an agent opened, resolved or moved the conversation here after a sync (seen time or status is no
#   longer the one the sync put). The source still lists it, but a later run never undoes what the agent did.
#
# Only update_all: no callback, notification, automation, webhook or message to the customer. The first sync
# keeps in the import marker what it changed (status and seen times before) and every sync what it put, so it
# can be undone by hand. The unread counts of the menus (inbox, label, team, filters) are a Redis cache, so the
# changed conversations go through Conversations::UnreadCounts::Notifier, as an update by an agent would.
# Dry by default. The result has ids of the source only, never names, phones or texts.
class InboxHistoryImport::UnreadSync
  VISIBLE = %w[open pending].freeze
  # Ids listed in the result, at most (the counts are always whole).
  MAX_IDS = 300
  ONE_MICROSECOND = Rational(1, 1_000_000)
  # Unread in the source and not shown as such here: nothing is lost only when these are empty.
  LOST = %w[ausentes falta_copiar divergentes].freeze
  # Handled by an agent here: listed, left as they are.
  HANDLED_HERE = %w[respondidas_aqui lidas_aqui].freeze
  LISTS = (LOST + HANDLED_HERE).freeze

  def initialize(account:, inbox:, source:, apply: false)
    @account = account
    @inbox = inbox
    @source = source
    @apply = apply
  end

  def perform
    @result = new_result
    @synced = Set.new
    @result['chatwoot_antes'] = unread_conversations.count
    @source.each_unread { |item| sync(item) }
    @result['chatwoot_depois'] = unread_conversations.count unless dry?
    @result['so_no_chatwoot'] = source_ids(unread_conversations.where.not(id: @synced.to_a))
    @result['nada_perdido'] = LOST.all? { |list| @result[list].empty? } && @result['a_corrigir'].zero?
    invalidate_filtered_counts if @counts_changed
    @result
  end

  private

  def dry?
    !@apply
  end

  def new_result
    { 'aplicado' => @apply, 'v3_conversas' => 0, 'v3_mensagens' => 0, 'chatwoot_antes' => 0, 'chatwoot_depois' => nil,
      'ja_certas' => 0, 'visto_ajustado' => 0, 'reabertas' => Hash.new(0), 'a_corrigir' => 0, 'so_no_chatwoot' => [] }
      .merge(LISTS.index_with { [] })
  end

  def sync(item)
    count = item['nao_lidas'].to_i
    return if count <= 0

    @result['v3_conversas'] += 1
    @result['v3_mensagens'] += count
    external_id = item['conversa_id'].to_s
    conversation = conversations.find_by(identifier: "#{InboxHistoryImport::SOURCE}:#{external_id}")
    return add('ausentes', external_id) if conversation.nil?

    @synced << conversation.id
    return add('lidas_aqui', external_id) if changed_here?(conversation)

    first = first_unread(conversation, count, item['primeira_nao_lida_id'])
    return add('falta_copiar', external_id) if first.nil?
    return add('respondidas_aqui', external_id) if answered_here?(conversation, first)

    sync_conversation(conversation, external_id, count, first.created_at - ONE_MICROSECOND)
  end

  def sync_conversation(conversation, external_id, count, seen_at)
    unread_now = unread_since(conversation, conversation.agent_last_seen_at || Time.zone.at(0))
    unread_after = unread_since(conversation, seen_at)
    add('divergentes', { 'conversa' => external_id, 'v3' => count, 'chatwoot' => unread_after }) if unread_after != count

    fix_seen = unread_now != unread_after
    reopen = VISIBLE.exclude?(conversation.status)
    return already_right(conversation, count) unless fix_seen || reopen

    count_change(conversation, fix_seen, reopen)
    update(conversation, count, fix_seen && seen_at, reopen) unless dry?
  end

  # Still keeps what is there now as what the sync put, so a later read here is seen as one.
  def already_right(conversation, count)
    @result['ja_certas'] += 1
    update(conversation, count, nil, false) unless dry? || marked?(conversation, count)
  end

  def count_change(conversation, fix_seen, reopen)
    @result['visto_ajustado'] += 1 if fix_seen
    @result['reabertas'][conversation.status] += 1 if reopen
    @result['a_corrigir'] += 1 if dry?
  end

  # The message the source names as the first unread one. With no id from the source: the count-th last
  # customer message, else the first one (all of them unread). A read message with the same time as the first
  # unread one counts as unread too, and the conversation shows in divergentes.
  def first_unread(conversation, count, first_unread_id)
    return incoming(conversation).find_by("#{InboxHistoryImport::Importer::EXTERNAL_ID_SQL} = ?", first_unread_id.to_s) if first_unread_id.present?

    incoming(conversation).reorder(created_at: :desc, id: :desc).offset(count - 1).first ||
      incoming(conversation).reorder(:created_at, :id).first
  end

  # A message sent here (not copied from the source) after the first unread one.
  def answered_here?(conversation, first)
    Message.where(conversation_id: conversation.id, message_type: :outgoing, private: false)
           .where('created_at > ?', first.created_at)
           .where("NOT (COALESCE(additional_attributes, '{}'::jsonb) ? 'import')").exists?
  end

  # Seen time or status is no longer what the last sync put: an agent did something here.
  def changed_here?(conversation)
    put = marker(conversation)['posto']
    put.present? && put != state(conversation)
  end

  def marked?(conversation, count)
    marker(conversation)['posto'].present? && marker(conversation)['v3'] == count
  end

  def marker(conversation)
    conversation.additional_attributes&.dig('import', 'nao_lidas') || {}
  end

  def state(conversation)
    { 'status' => conversation.status, 'agent_last_seen_at' => conversation.agent_last_seen_at&.iso8601(6) }
  end

  def update(conversation, count, seen_at, reopen)
    before = state(conversation).merge('assignee_last_seen_at' => conversation.assignee_last_seen_at&.iso8601(6))
    changes = {}
    if seen_at
      changes[:agent_last_seen_at] = seen_at
      changes[:assignee_last_seen_at] = seen_at if conversation.assignee_id
    end
    if reopen
      changes[:status] = Conversation.statuses[:open]
      changes[:snoozed_until] = nil
    end
    scope = Conversation.where(id: conversation.id)
    scope.update_all(changes) if changes.present? # rubocop:disable Rails/SkipsModelValidations
    conversation.reload
    scope.update_all(additional_attributes: marked(conversation, count, before)) # rubocop:disable Rails/SkipsModelValidations
    refresh_counts(conversation) if changes.present?
  end

  # 'posto' is read back from the database, so the next run compares like with like.
  def marked(conversation, count, before)
    attributes = (conversation.additional_attributes || {}).deep_dup
    import = attributes['import'] ||= {}
    first_before = import.dig('nao_lidas', 'antes') || before
    import['nao_lidas'] = { 'v3' => count, 'em' => Time.current.iso8601, 'antes' => first_before, 'posto' => state(conversation) }
    attributes
  end

  # Same path as an update by an agent: the cached counts of the menus move and open screens are told to fetch
  # them again (ActionCable to agents only).
  def refresh_counts(conversation)
    ::Conversations::UnreadCounts::Notifier.new(conversation).perform
    @counts_changed = true
  end

  def invalidate_filtered_counts
    ::Conversations::UnreadCounts::FilteredCountInvalidator.new(@account).conversation_changed!
  end

  def add(list, value)
    @result[list] << value if @result[list].size < MAX_IDS
  end

  def conversations
    Conversation.where(account_id: @account.id, inbox_id: @inbox.id).where('conversations.identifier LIKE ?', "#{InboxHistoryImport::SOURCE}:%")
  end

  def incoming(conversation)
    Message.where(conversation_id: conversation.id, account_id: @account.id, message_type: :incoming)
  end

  def unread_since(conversation, time)
    incoming(conversation).where('created_at > ?', time).count
  end

  def unread_conversations
    conversations.where(
      'EXISTS (SELECT 1 FROM messages m WHERE m.conversation_id = conversations.id AND m.message_type = ? ' \
      'AND m.created_at > COALESCE(conversations.agent_last_seen_at, to_timestamp(0)))', Message.message_types[:incoming]
    )
  end

  def source_ids(scope)
    scope.limit(MAX_IDS).pluck(:identifier).map { |identifier| identifier.delete_prefix("#{InboxHistoryImport::SOURCE}:") }
  end
end
