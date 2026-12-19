# Deleting an inbox is slow: DeleteObjectJob removes its conversations in the
# background. Marking the inbox first makes it leave every list and stop its
# email sync at once. Only Chatwoot data is touched: nothing is ever deleted on
# the customer's mail server (IMAP, Outlook or Gmail).
module InboxPendingDeletion
  extend ActiveSupport::Concern

  included do
    scope :not_pending_deletion, -> { where(deletion_requested_at: nil) }
  end

  class_methods do
    # Fresh read from the database, for long running jobs holding an old copy.
    def gone_or_pending_deletion?(inbox_id)
      !where(id: inbox_id).not_pending_deletion.exists?
    end
  end

  def pending_deletion? = deletion_requested_at.present?

  def request_deletion!
    update_column(:deletion_requested_at, Time.current) unless pending_deletion? # rubocop:disable Rails/SkipsModelValidations
  end
end
