# Loads the per-row details of one page of mailbox threads with a fixed number
# of queries (no per-row lookups): latest message snippet, unread flag, message
# count, attachment flag, star and spam/trash state.
class Webmail::ThreadRowsLoader
  SNIPPET_LENGTH = 140
  VISIBLE_MESSAGE_TYPES = [0, 1].freeze

  Row = Struct.new(:conversation, :snippet, :unread, :messages_count, :has_attachments, :starred, :mailbox_folder,
                   :last_outgoing_at, :last_message_at, keyword_init: true)

  STATS_COLUMNS = [
    'messages.conversation_id',
    'COUNT(*) FILTER (WHERE messages.message_type IN (0, 1) AND messages.private = FALSE)',
    'BOOL_OR(messages.message_type = 0 AND (conversations.agent_last_seen_at IS NULL ' \
    'OR messages.created_at > conversations.agent_last_seen_at))',
    'MAX(messages.created_at) FILTER (WHERE messages.message_type = 1 AND messages.private = FALSE)',
    "MAX(#{Webmail::MailDate::MESSAGE_SQL}) FILTER (WHERE #{Webmail::MailDate::VISIBLE_MESSAGE})"
  ].freeze

  def initialize(conversations:, user:)
    @conversations = conversations.to_a
    @user = user
    @ids = @conversations.map(&:id)
  end

  def perform
    return [] if @ids.empty?

    @conversations.map { |conversation| build_row(conversation) }
  end

  def self.snippet_from(text)
    text.to_s.squish.truncate(SNIPPET_LENGTH, separator: ' ', omission: '…')
  end

  private

  def build_row(conversation)
    count, unread, last_outgoing_at, last_message_at = stats.fetch(conversation.id, [0, false, nil, nil])
    Row.new(
      conversation: conversation,
      snippet: self.class.snippet_from(snippets[conversation.id]),
      unread: unread || false,
      messages_count: count,
      has_attachments: attachment_conversation_ids.include?(conversation.id),
      starred: starred_ids.include?(conversation.id),
      mailbox_folder: states[conversation.id],
      last_outgoing_at: last_outgoing_at,
      last_message_at: last_message_at
    )
  end

  def stats
    @stats ||= Message.unscope(:order).joins(:conversation)
                      .where(conversation_id: @ids)
                      .group('messages.conversation_id')
                      .pluck(*STATS_COLUMNS.map { |column| Arel.sql(column) })
                      .to_h { |id, *values| [id, values] }
  end

  def snippets
    @snippets ||= Message.where(conversation_id: @ids, message_type: VISIBLE_MESSAGE_TYPES, private: false)
                         .select('DISTINCT ON (messages.conversation_id) messages.conversation_id, LEFT(messages.content, 600) AS snippet_source')
                         .reorder(Arel.sql("messages.conversation_id, #{Webmail::MailDate::MESSAGE_SQL} DESC, messages.id DESC"))
                         .to_h { |message| [message.conversation_id, message.snippet_source] }
  end

  def attachment_conversation_ids
    @attachment_conversation_ids ||= Attachment.joins(:message)
                                               .where(messages: { conversation_id: @ids, private: false })
                                               .distinct
                                               .pluck('messages.conversation_id')
                                               .to_set
  end

  def starred_ids
    @starred_ids ||= MailboxStar.where(user_id: @user.id, conversation_id: @ids).pluck(:conversation_id).to_set
  end

  def states
    @states ||= MailboxThreadState.where(conversation_id: @ids).pluck(:conversation_id, :folder).to_h
  end
end
