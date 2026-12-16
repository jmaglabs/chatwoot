# Separates email inboxes from conversation channels (WhatsApp, website, social...) in reports.
#
# Modes: 'channels' (no email inboxes), 'email' (only email inboxes) and 'all'.
# Report controllers set Current.report_channel_scope from the channel_scope param, with 'channels' as the default.
# Without a mode (jobs, console, other callers) relations stay unchanged.
#
# In 'email' and 'all' modes, emails imported from a mailbox's history do not count. They are saved when the
# import runs, so they would show up as traffic at that hour. An incoming email counts as imported when the date
# in its own header is more than IMPORT_GAP older than the moment it was saved. A conversation with an imported
# email is an imported conversation, and its reporting events do not count either.
module Reports::ChannelScope
  MODES = %w[channels email all].freeze
  DEFAULT_MODE = 'channels'.freeze
  EMAIL_CHANNEL_TYPES = Conversations::ChannelRule::EMAIL_CHANNEL_TYPES
  IMPORT_GAP = '2 hours'.freeze
  ISO_DATE_PATTERN = '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}'.freeze
  # content_attributes is a json column that the model's JSON coder fills with a JSON string, so most rows hold
  # the attributes as text inside a string. Rows holding a plain object are read as they are.
  CONTENT_ATTRIBUTES = <<~SQL.squish.freeze
    (CASE json_typeof(messages.content_attributes)
      WHEN 'object' THEN messages.content_attributes
      WHEN 'string' THEN CASE WHEN messages.content_attributes #>> '{}' LIKE '{%'
        THEN (messages.content_attributes #>> '{}')::json END
    END)
  SQL
  EMAIL_DATE = "#{CONTENT_ATTRIBUTES} #>> '{email,date}'".freeze
  IMPORTED_EMAIL_CONDITION = <<~SQL.squish.freeze
    (CASE WHEN #{EMAIL_DATE} ~ '#{ISO_DATE_PATTERN}'
      THEN (#{EMAIL_DATE})::timestamptz AT TIME ZONE 'UTC' END) < messages.created_at - INTERVAL '#{IMPORT_GAP}'
  SQL

  module_function

  def normalize(value)
    MODES.include?(value.to_s) ? value.to_s : DEFAULT_MODE
  end

  def current
    Current.report_channel_scope.presence
  end

  # Filters a relation of conversations, messages, reporting events, CSAT responses or applied SLAs.
  # inbox_selected: the report is about one inbox the user picked, so it shows that inbox whatever the mode,
  # but still without imported history.
  def filter(relation, account:, inbox_selected: false, mode: current)
    return relation if mode.blank?

    mode = 'all' if inbox_selected
    table = relation.klass.table_name
    return filter_by_conversation(relation, account, mode, table) unless relation.klass.column_names.include?('inbox_id')

    relation = restrict_inboxes(relation, account, mode, table)
    return relation if mode == 'channels'

    exclude_imports(relation, account, table)
  end

  # Conversations that count in the current mode, for relations joined to conversations by another path.
  def conversations(account, mode: current)
    filter(account.conversations.unscope(:order), account: account, mode: mode)
  end

  def email_inbox_ids(account)
    Conversations::ChannelRule.email_inbox_ids(account)
  end

  def imported_messages(account)
    Message.unscope(:order)
           .where(account_id: account.id, inbox_id: email_inbox_ids(account), message_type: :incoming)
           .where(IMPORTED_EMAIL_CONDITION)
  end

  def imported_conversation_ids(account)
    imported_messages(account).select(:conversation_id)
  end

  def restrict_inboxes(relation, account, mode, table)
    case mode
    when 'channels'
      relation.where("#{table}.inbox_id IS NULL OR #{table}.inbox_id NOT IN (#{email_inbox_ids(account).to_sql})")
    when 'email'
      relation.where(table => { inbox_id: email_inbox_ids(account) })
    else
      relation
    end
  end

  def exclude_imports(relation, account, table)
    return relation.where.not(table => { id: imported_messages(account).select(:id) }) if table == 'messages'

    column = table == 'conversations' ? 'id' : 'conversation_id'
    relation.where("#{table}.#{column} IS NULL OR #{table}.#{column} NOT IN (#{imported_conversation_ids(account).to_sql})")
  end

  # For tables without inbox_id. The relation is already limited to the account; the conversation lists only add the rule.
  def filter_by_conversation(relation, account, mode, table)
    return relation if relation.klass.column_names.exclude?('conversation_id')

    email_conversations = Conversation.where(inbox_id: email_inbox_ids(account)).select(:id)
    case mode
    when 'channels'
      relation.where.not(table => { conversation_id: email_conversations })
    when 'email'
      relation.where(table => { conversation_id: email_conversations })
              .where.not(table => { conversation_id: imported_conversation_ids(account) })
    else
      relation.where.not(table => { conversation_id: imported_conversation_ids(account) })
    end
  end

  private_class_method :restrict_inboxes, :exclude_imports, :filter_by_conversation
end
