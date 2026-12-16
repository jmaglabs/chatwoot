# Builds the list of threads for one mailbox folder. Folders are views over
# existing conversations: status, message direction, per-user stars and the
# account-wide spam/trash state.
class Webmail::ThreadQuery
  FOLDERS = %w[inbox starred sent archived spam trash all].freeze
  ACTIVE_STATUSES = %w[open pending snoozed].freeze
  MAX_QUERY_LENGTH = 200

  INCOMING_EXISTS = <<~SQL.squish.freeze
    EXISTS (SELECT 1 FROM messages WHERE messages.conversation_id = conversations.id AND messages.message_type = 0)
  SQL
  OUTGOING_EXISTS = <<~SQL.squish.freeze
    EXISTS (SELECT 1 FROM messages WHERE messages.conversation_id = conversations.id
            AND messages.message_type = 1 AND messages.private = FALSE)
  SQL
  WITHOUT_STATE = <<~SQL.squish.freeze
    NOT EXISTS (SELECT 1 FROM mailbox_thread_states WHERE mailbox_thread_states.conversation_id = conversations.id)
  SQL
  NOT_IN_TRASH = <<~SQL.squish.freeze
    NOT EXISTS (SELECT 1 FROM mailbox_thread_states WHERE mailbox_thread_states.conversation_id = conversations.id
                AND mailbox_thread_states.folder = 'trash')
  SQL
  IN_STATE_FOLDER = <<~SQL.squish.freeze
    EXISTS (SELECT 1 FROM mailbox_thread_states WHERE mailbox_thread_states.conversation_id = conversations.id
            AND mailbox_thread_states.folder = :folder)
  SQL
  STARRED = <<~SQL.squish.freeze
    EXISTS (SELECT 1 FROM mailbox_stars WHERE mailbox_stars.conversation_id = conversations.id AND mailbox_stars.user_id = :user_id)
  SQL
  SEARCH = <<~SQL.squish.freeze
    (conversations.additional_attributes ->> 'mail_subject') ILIKE :term
    OR EXISTS (SELECT 1 FROM contacts WHERE contacts.id = conversations.contact_id
               AND (contacts.name ILIKE :term OR contacts.email ILIKE :term))
    OR EXISTS (SELECT 1 FROM messages WHERE messages.conversation_id = conversations.id
               AND messages.message_type IN (0, 1) AND messages.content ILIKE :term)
  SQL
  LAST_OUTGOING_AT = <<~SQL.squish.freeze
    (SELECT MAX(messages.created_at) FROM messages WHERE messages.conversation_id = conversations.id
     AND messages.message_type = 1 AND messages.private = FALSE) DESC NULLS LAST, conversations.id DESC
  SQL

  # Newest email first by the date on the email, not the import time.
  LAST_MESSAGE_AT = "#{Webmail::MailDate::THREAD_SQL} DESC NULLS LAST, conversations.last_activity_at DESC, conversations.id DESC".freeze

  class InvalidFolder < StandardError; end

  attr_reader :access, :folder, :inbox, :label, :query

  def initialize(access:, folder: nil, inbox: nil, label: nil, query: nil)
    @access = access
    @folder = folder.presence || 'inbox'
    @inbox = inbox
    @label = label.presence
    @query = query.to_s.strip.first(MAX_QUERY_LENGTH)
    raise InvalidFolder, @folder unless FOLDERS.include?(@folder)
  end

  def perform
    scope = access.conversations
    scope = scope.where(inbox_id: inbox.id) if inbox
    scope = apply_folder(scope)
    scope = scope.tagged_with(label, on: :labels) if label
    scope = scope.where(SEARCH, term: "%#{ActiveRecord::Base.sanitize_sql_like(query)}%") if query.present?
    apply_order(scope)
  end

  private

  def apply_folder(scope)
    case folder
    when 'inbox' then scope.where(status: ACTIVE_STATUSES).where(INCOMING_EXISTS).where(WITHOUT_STATE)
    when 'starred' then scope.where(STARRED, user_id: access.user.id).where(NOT_IN_TRASH)
    when 'sent' then scope.where(OUTGOING_EXISTS).where(NOT_IN_TRASH)
    when 'archived' then scope.where(status: :resolved).where(WITHOUT_STATE)
    when 'spam', 'trash' then scope.where(IN_STATE_FOLDER, folder: folder)
    else scope.where(WITHOUT_STATE)
    end
  end

  def apply_order(scope)
    return scope.order(Arel.sql(LAST_OUTGOING_AT)) if folder == 'sent'

    scope.order(Arel.sql(LAST_MESSAGE_AT))
  end
end
