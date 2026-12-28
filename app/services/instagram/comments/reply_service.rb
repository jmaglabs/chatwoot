# The public reply to a comment, of the team or of an automation (without user).
class Instagram::Comments::ReplyService
  # What Instagram accepts in a caption, as it documents no limit for comments. Facebook accepts more.
  MAX_LENGTH = 2200

  pattr_initialize [:comment!, :user]

  def perform(text)
    text = text.to_s.strip
    raise Instagram::Comments::Refused, :blank if text.blank?
    raise Instagram::Comments::Refused, :too_long if text.length > MAX_LENGTH
    raise Instagram::Comments::Refused, :not_repliable unless comment.repliable?

    record(api.reply(comment, text), text)
  end

  private

  def api
    @api ||= comment.inbox.channel.comments_api
  end

  def record(external_id, text)
    reply = Instagram::Comments::Recorder.new(post: comment.instagram_post).perform(
      external_id: external_id, parent_external_id: comment.thread_external_id, text: text, user: user, commented_at: Time.current,
      from_external_id: api.account_id, username: api.account_name
    )
    InstagramComment.broadcast(comment.inbox, comment.instagram_post_id)
    reply
  end
end
