# Hides, shows and deletes a comment in the network. Deleting has no way back there.
class Instagram::Comments::ModerationService
  pattr_initialize [:comment!]

  def hide(hidden)
    raise Instagram::Comments::Refused, :not_hideable unless comment.hideable?

    api.hide(comment.external_id, hidden)
    comment.update!(hidden: hidden)
    broadcast
  end

  def destroy
    raise Instagram::Comments::Refused, :live if comment.live

    api.delete(comment.external_id)
    forget
  rescue Instagram::GraphClient::Error => e
    # Already deleted in the app of the network: that is what was asked.
    raise unless e.kind == :gone && forget_if_gone
  end

  # Meta says the same of what was deleted and of what the login may not see. While it still shows the post, the
  # comment is really gone.
  def forget_if_gone
    api.exists?(comment.instagram_post.external_id) && forget
    true
  rescue Instagram::GraphClient::Error
    false
  end

  # Its replies go with it. The row stays, without what was written: a late webhook must not bring the comment back.
  def forget
    comments = comment.inbox.instagram_comments
    comments = comment.parent_external_id ? comments.where(id: comment.id) : comments.in_thread(comment.external_id)
    comments.update_all(deleted_at: Time.current, text: nil) # rubocop:disable Rails/SkipsModelValidations
    broadcast
  end

  private

  def api
    @api ||= comment.inbox.channel.comments_api
  end

  def broadcast
    InstagramComment.broadcast(comment.inbox, comment.instagram_post_id)
  end
end
