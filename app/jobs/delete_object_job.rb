class DeleteObjectJob < ApplicationJob
  queue_as :low

  BATCH_SIZE = 5_000

  def perform(object, user = nil, ip = nil)
    # Pre-purge heavy associations for large objects to avoid
    # timeouts & race conditions due to destroy_async fan-out.
    purge_heavy_associations(object)
    purge_inbox_leftovers(object) if object.is_a?(Inbox)
    AuditLogs::Recorder.with_actor(user, ip) { object.destroy! }
    process_post_deletion_tasks(object, user, ip)
  end

  def process_post_deletion_tasks(object, user, ip)
    AuditLogs::Recorder.conversation_deleted(object, user, ip) if object.is_a?(Conversation)
    Webmail::SyncStatus.clear(object) if object.is_a?(Inbox)
  end

  private

  def heavy_associations
    {
      Account => %i[conversations contacts inboxes reporting_events],
      # Messages first and in this job: nothing of a deleted inbox waits for
      # follow-up jobs, and the Webmail never shows a half deleted thread.
      Inbox => %i[messages conversations contact_inboxes reporting_events]
    }.freeze
  end

  def purge_heavy_associations(object)
    klass = heavy_associations.keys.find { |k| object.is_a?(k) }
    return unless klass

    heavy_associations[klass].each do |assoc|
      next unless object.respond_to?(assoc)

      batch_destroy(object.public_send(assoc))
    end
  end

  # An email sync that was already running can save a last email while the
  # batches above run; it is removed here, before the inbox row goes. Drafts of
  # the Webmail are removed too (the database would also cascade them).
  # Only Chatwoot data: nothing is deleted on the customer's mail server.
  def purge_inbox_leftovers(inbox)
    %i[messages conversations].each { |assoc| batch_destroy(inbox.public_send(assoc)) }
    MailboxDraft.where(inbox_id: inbox.id).delete_all
  end

  def batch_destroy(relation)
    relation.find_in_batches(batch_size: BATCH_SIZE) do |batch|
      batch.each(&:destroy!)
    end
  end
end
