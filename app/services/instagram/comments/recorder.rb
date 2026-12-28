# Keeps one comment of a post. The same comment comes more than once (webhook, reading of the post, reply sent from
# here), in any order: it is always one row, found by the id the network gave it.
#
# attributes: external_id, parent_external_id, from_external_id, username, text, commented_at, hidden, live, like_count,
# user, ad_external_id, ad_title. What is nil is not known and keeps what is there.
class Instagram::Comments::Recorder
  pattr_initialize [:post!]

  def perform(attributes)
    comment = save_comment(attributes)
    refresh_thread(comment.thread_external_id)
    comment.reload
  end

  # What the account said last answers everything said before it in the thread, also when written in the app of the network.
  def refresh_thread(root_id)
    thread = inbox.instagram_comments.kept.in_thread(root_id)
    answered_at = thread.where(from_me: true).maximum(:commented_at)

    # rubocop:disable Rails/SkipsModelValidations
    thread.where(external_id: root_id).update_all(last_activity_at: thread.maximum(:commented_at)) if thread.exists?(external_id: root_id)
    thread.awaiting_reply.where(commented_at: ..answered_at).update_all(answered_at: answered_at) if answered_at
    # rubocop:enable Rails/SkipsModelValidations
  end

  private

  delegate :inbox, to: :post

  def save_comment(attributes, retried: false)
    comment = inbox.instagram_comments.find_or_initialize_by(external_id: attributes[:external_id])
    # The network still shows what was anonymized here (LGPD): reading it again must not bring the person back.
    return comment if comment.deleted_at || comment.anonymized?

    assign(comment, attributes)
    comment.save!
    comment
  rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
    raise if retried

    # Told by the webhook and by a reading at the same time: the other one just created it.
    save_comment(attributes, retried: true)
  end

  def assign(comment, attributes)
    attributes = attributes.except(:text) if comment.text.present?
    comment.assign_attributes(attributes.compact)
    comment.parent_external_id = root_of(comment.parent_external_id) if comment.parent_external_id
    comment.assign_attributes(account_id: post.account_id, instagram_post: post, from_me: comment.from_me || from_me?(comment))
    comment.assign_attributes(deleted_at: Time.current, text: nil) if thread_deleted?(comment)
  end

  # On Facebook a reply may answer another reply: here a thread has a single level.
  def root_of(parent_id)
    inbox.instagram_comments.where(external_id: parent_id).pick(:parent_external_id) || parent_id
  end

  # Deleting a comment deletes its replies; one told only after that would wait for an answer nobody can give.
  def thread_deleted?(comment)
    comment.parent_external_id.present? &&
      inbox.instagram_comments.where.not(deleted_at: nil).exists?(external_id: comment.parent_external_id)
  end

  def from_me?(comment)
    comment.user_id.present? || inbox.channel.comments_api.from_account?(comment)
  end
end
