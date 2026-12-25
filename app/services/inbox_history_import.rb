# Imports the message history of an external inbox (first: the old UUCAB inbox) into a Chatwoot
# inbox, without sending anything to customers. See docs/inbox-history-import.md.
module InboxHistoryImport
  # Saved as additional_attributes['import']['source'] on every record the import writes.
  SOURCE = 'inbox_history_import'.freeze

  # The source no longer has the file (deleted or never copied): the message keeps a placeholder text.
  class AttachmentUnavailable < StandardError; end

  # The export refused the number (400, or a 404 that is not anexo_indisponivel): the number may have left
  # the list of the source. The whole run stops, nothing is marked unavailable, and the source must be told.
  class SourceRefused < StandardError; end

  # The export got slow or answered 5xx while two numbers ran at once: the process started with
  # RITMO_PARAR_SE_DEGRADADO=1 stops the same way, and the other number goes on at 60 a minute.
  SourceSlow = Class.new(SourceRefused)
end
