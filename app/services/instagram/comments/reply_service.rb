# The public reply to a comment, of the team or of an automation (without user).
class Instagram::Comments::ReplyService
  # What Instagram accepts in a caption; it documents no limit for comments.
  MAX_LENGTH = 2200

  pattr_initialize [:comment!, :user]

  def perform(text)
    text = text.to_s.strip
    raise Instagram::Comments::Refused, :blank if text.blank?
    raise Instagram::Comments::Refused, :too_long if text.length > MAX_LENGTH
    raise Instagram::Comments::Refused, :not_repliable unless comment.repliable?

    data = Instagram::GraphClient.new(comment.inbox.channel).post("#{comment.external_id}/replies", message: text)
    record(data['id'], text)
  end

  private

  def record(external_id, text)
    channel = comment.inbox.channel
    reply = Instagram::Comments::Recorder.new(post: comment.instagram_post).perform(
      external_id: external_id, parent_external_id: comment.thread_external_id, text: text, user: user, commented_at: Time.current,
      from_external_id: channel.instagram_id, username: channel.provider_name
    )
    InstagramComment.broadcast(comment.inbox, comment.instagram_post_id)
    reply
  end
end
