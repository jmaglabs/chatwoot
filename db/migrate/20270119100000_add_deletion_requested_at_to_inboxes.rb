# Marks an inbox as being deleted, so it leaves the lists and stops syncing
# right away while DeleteObjectJob removes its data in the background.
class AddDeletionRequestedAtToInboxes < ActiveRecord::Migration[7.1]
  def change
    add_column :inboxes, :deletion_requested_at, :datetime
  end
end
