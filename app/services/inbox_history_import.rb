# Imports the message history of an external inbox (first: the old UUCAB inbox) into a Chatwoot
# inbox, without sending anything to customers. See docs/inbox-history-import.md.
module InboxHistoryImport
  # Saved as additional_attributes['import']['source'] on every record the import writes.
  SOURCE = 'inbox_history_import'.freeze

  # The source no longer has the file (deleted or never copied): the message keeps a placeholder text.
  class AttachmentUnavailable < StandardError; end
end
