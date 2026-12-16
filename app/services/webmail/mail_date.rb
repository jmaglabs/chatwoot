# SQL for the date a mailbox shows for a message: the Date header of the email
# (content_attributes.email.date, saved on import) instead of the moment
# Chatwoot imported it. An IMAP account connected today imports old mail with
# today's created_at, so created_at alone shows every message at the same time.
#
# The header is used only when it is a well-formed ISO 8601 time (as saved by
# MailPresenter) and never after the import, so a wrong clock on the sender's
# side cannot push a message to the top. Messages without it (sent from
# Chatwoot, or without a header) keep created_at.
#
# Reading the header parses the stored email JSON, so it is limited to
# incoming mail; if mailboxes grow large, the thread date can move to an
# indexed column filled on import.
module Webmail::MailDate
  HEADER = "((messages.content_attributes #>> '{}')::jsonb -> 'email' ->> 'date')".freeze
  ISO_PATTERN = '^\d{4}-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])T([01]\d|2[0-3]):[0-5]\d:[0-5]\d(\.\d+)?(Z|[+-]\d{2}:\d{2})$'.freeze

  # messages.created_at is a UTC timestamp without zone; the header is turned
  # into the same kind of value so LEAST compares like with like (LEAST skips NULL).
  MESSAGE_SQL = <<~SQL.squish.freeze
    LEAST(messages.created_at,
          CASE WHEN messages.message_type = 0 AND #{HEADER} ~ '#{ISO_PATTERN}' THEN (#{HEADER}::timestamptz AT TIME ZONE 'UTC') END)
  SQL

  VISIBLE_MESSAGE = 'messages.message_type IN (0, 1) AND messages.private = FALSE'.freeze

  # Date of the newest visible message of each conversation in the outer query.
  THREAD_SQL = <<~SQL.squish.freeze
    (SELECT MAX(#{MESSAGE_SQL}) FROM messages
     WHERE messages.conversation_id = conversations.id AND #{VISIBLE_MESSAGE})
  SQL
end
