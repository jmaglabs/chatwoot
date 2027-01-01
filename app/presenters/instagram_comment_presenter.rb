# The posts and comment threads of the page "Comentários".
class InstagramCommentPresenter
  INCLUDES = [:instagram_post, :user, :conversation, { inbox: :channel, automation_run: :automation }].freeze

  def self.posts(posts)
    awaiting = InstagramComment.awaiting_reply.where(instagram_post_id: posts.map(&:id)).group(:instagram_post_id).count
    posts.map { |post| post_payload(post).merge(awaiting_count: awaiting.fetch(post.id, 0)) }
  end

  def self.post_payload(post)
    {
      id: post.id, inbox_id: post.inbox_id, caption: post.caption, media_type: post.media_type, product_type: post.product_type,
      permalink: post.permalink, thumbnail_url: post.thumbnail_url, posted_at: post.posted_at&.to_i,
      comments_count: post.comments_count, like_count: post.like_count
    }
  end

  # The inbox of a page is named after its chats (such as "Messenger"), and here are only the comments of its posts.
  def self.inbox_name(inbox)
    return inbox.name unless inbox.channel.is_a?(Channel::FacebookPage)

    inbox.account.facebook_pages.many? ? "#{inbox.channel.name} (#{inbox.name})" : inbox.channel.name
  end

  # Where a comment was made: "Facebook (name of the page)", never the name of the inbox of its chats.
  def self.place(inbox)
    return inbox.name unless inbox.facebook?

    page = inbox.channel.provider_name.presence
    page ? "Facebook (#{page})" : inbox.channel.name
  end

  # label: the name and the account behind it, such as "Instagram (@loja)" and "Facebook (Loja Azul)".
  def self.inbox(inbox)
    api = inbox.channel.comments_api
    account = api.account_label
    name = inbox.channel.is_a?(Channel::FacebookPage) ? inbox.channel.name : inbox.name
    { id: inbox.id, name: inbox_name(inbox), username: api.account_name, account: account,
      label: account ? "#{name} (#{account})" : inbox_name(inbox) }
  end

  # threads: comments made on the post, in the order of the page. Each one goes with its replies, oldest first.
  def self.threads(threads)
    threads = threads.to_a
    replies = replies_of(threads)
    needs_you = InstagramComment.needs_person.where(id: threads.map(&:id) + replies.values.flatten.map(&:id)).pluck(:id).to_set
    threads.map do |thread|
      new(thread).thread_payload(needs_you).merge(
        post: post_payload(thread.instagram_post),
        replies: replies.fetch(thread.external_id, []).map { |reply| new(reply).thread_payload(needs_you) }
      )
    end
  end

  def self.replies_of(threads)
    InstagramComment.kept.where(inbox_id: threads.map(&:inbox_id).uniq, parent_external_id: threads.map(&:external_id))
                    .includes(*INCLUDES)
                    .order(:commented_at, :id).group_by(&:parent_external_id)
  end
  private_class_method :replies_of

  pattr_initialize :comment

  def payload
    {
      **comment.slice(:id, :username, :text, :from_me, :live, :hidden, :like_count).symbolize_keys,
      commented_at: comment.commented_at.to_i, awaiting_reply: comment.awaiting_reply?, can: comment.possible_actions,
      user_name: comment.user&.available_name, private_replied_at: comment.private_replied_at&.to_i,
      conversation_id: comment.conversation&.display_id, profile_url: comment.profile_url,
      **origin_payload
    }
  end

  # needs_you: the ids of the comments that wait for a person (InstagramComment.needs_person).
  def thread_payload(needs_you)
    payload.merge(needs_you: needs_you.include?(comment.id), ai: ai_payload)
  end

  # While nobody answered: the reply that the AI suggested (sending: approved, on its way) or why it left it to the team.
  def ai_payload
    return unless comment.awaiting_reply?

    run = comment.automation_run
    return suggestion(run) if run && run.finished_at.nil? && (run.needs_approval || run.approved_by_id)

    note = team_note(run)
    { note: note } if note
  end

  private

  def origin_payload
    { inbox_name: self.class.place(comment.inbox), url: comment.facebook_url, unnamed_by_facebook: comment.unnamed_by_facebook?,
      ad: ({ title: comment.ad_title } if comment.ad_external_id) }
  end

  # What "Responder todos com IA" left is newer than what an automation did.
  def team_note(run)
    return I18n.t("instagram_comment_agent.notes.#{comment.ai_note_for_team}") if comment.ai_note_for_team

    InstagramCommentAutomationPresenter.failure(run.error_code) if run&.status == 'for_team'
  end

  def suggestion(run)
    automation = run.automation
    direct = automation.fill(automation.direct_text, comment.username.to_s) if run.direct_pending?
    direct &&= Instagram::Comments::PrivateReplyService.plain_text(direct, automation.direct_buttons)
    { suggestion: run.ai_reply, sending: !run.needs_approval, direct: direct }
  end
end
