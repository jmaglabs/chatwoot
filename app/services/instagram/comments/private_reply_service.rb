# The private reply to a comment, of the team or of an automation (without user): one message in the direct of who
# commented, kept in a conversation of the inbox like any other. Instagram takes one per comment, up to 7 days after it;
# the person answers and the talk goes on.
# https://developers.facebook.com/docs/instagram-platform/private-replies
class Instagram::Comments::PrivateReplyService
  MAX_BYTES = 1000
  # In the additional_attributes of a conversation that an automation started.
  STARTED_BY = 'instagram_comment_automation'.freeze

  pattr_initialize [:comment!, :user]

  # buttons: links to open, [{ 'title' => 'See more', 'url' => 'https://...' }].
  def self.plain_text(text, buttons)
    [text, *buttons.map { |button| "#{button['title']}: #{button['url']}" }].join("\n\n")
  end

  def perform(text, buttons: [])
    text = text.to_s.strip
    plain_text = self.class.plain_text(text, buttons)
    check(plain_text)
    claim
    data = send_reply(text, buttons)
    message = keep_message(data, plain_text)
    comment.update!(conversation: message.conversation, answered_at: comment.answered_at || Time.current)
    InstagramComment.broadcast(inbox, comment.instagram_post_id)
    message
  end

  private

  delegate :inbox, to: :comment

  def check(text)
    raise Instagram::Comments::Refused, :blank if text.blank?
    raise Instagram::Comments::Refused, :too_long if text.bytesize > MAX_BYTES
    raise Instagram::Comments::Refused, :not_private_repliable unless comment.private_repliable?

    check_contact
  end

  def check_contact
    contact_inbox = inbox.contact_inboxes.find_by(source_id: comment.from_external_id)
    return if contact_inbox.nil?
    raise Instagram::Comments::Refused, :blacklisted if ContactBlacklist.blocked?(contact_inbox.contact)

    conversation = active_conversation(contact_inbox)
    return if user.nil? || conversation.nil? || Conversations::ReplyRule.new(conversation: conversation, user: user).can_reply?

    raise Instagram::Comments::Refused.new(:conversation_of_other, conversation: conversation)
  end

  # Two people clicking at the same time: only one sends.
  def claim
    claimed = InstagramComment.where(id: comment.id, private_replied_at: nil).update_all(private_replied_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    raise Instagram::Comments::Refused, :not_private_repliable if claimed.zero?

    comment.reload
  end

  def send_reply(text, buttons)
    buttons.any? ? post_buttons(text, buttons) : post_message(text: text)
  rescue Instagram::GraphClient::Error
    comment.update!(private_replied_at: nil)
    raise
  end

  # Instagram documents only text here. If it refuses the buttons nothing was sent, and the links go in the text.
  def post_buttons(text, buttons)
    links = buttons.map { |button| { type: 'web_url', title: button['title'], url: button['url'] } }
    post_message(attachment: { type: 'template', payload: { template_type: 'button', text: text, buttons: links } })
  rescue Instagram::GraphClient::Error => e
    raise unless e.kind == :refused

    post_message(text: self.class.plain_text(text, buttons))
  end

  def post_message(message)
    Instagram::GraphClient.new(inbox.channel).post("#{inbox.channel.instagram_id}/messages",
                                                   recipient: { comment_id: comment.external_id }, message: message)
  end

  # With the id of Instagram the message is not sent again, and its echo is recognized.
  def keep_message(data, text)
    contact_inbox = find_or_create_contact_inbox(data['recipient_id'].to_s)
    conversation = active_conversation(contact_inbox) || create_conversation(contact_inbox)
    inbox.channel.find_message_by_source_id(data['message_id']) ||
      conversation.messages.create!(account_id: inbox.account_id, inbox_id: inbox.id, message_type: :outgoing, content: text,
                                    sender: user, source_id: data['message_id'])
  end

  def find_or_create_contact_inbox(source_id)
    contact_inbox = inbox.contact_inboxes.find_by(source_id: source_id) ||
                    inbox.channel.create_contact_inbox(source_id, comment.username.presence || source_id)
    contact = contact_inbox.contact
    if comment.username.present? && contact.additional_attributes['social_instagram_user_name'].blank?
      profile = { 'social_profiles' => { 'instagram' => comment.username }, 'social_instagram_user_name' => comment.username }
      contact.update!(additional_attributes: contact.additional_attributes.merge(profile))
    end
    contact_inbox
  end

  # The conversation a direct of this person would go to (Messages::Instagram::BaseMessageBuilder).
  def active_conversation(contact_inbox)
    conversations = inbox.conversations.where(contact_id: contact_inbox.contact_id).order(created_at: :desc)
    conversations = conversations.where.not(status: :resolved) unless inbox.lock_to_single_conversation
    conversations.first
  end

  # What an automation starts stays snoozed, out of the open ones, until the person answers.
  def create_conversation(contact_inbox)
    Conversation.create!(account_id: inbox.account_id, inbox_id: inbox.id, contact_id: contact_inbox.contact_id,
                         contact_inbox_id: contact_inbox.id, assignee_id: user&.id, status: user ? :open : :snoozed,
                         additional_attributes: user ? {} : { STARTED_BY => true })
  end
end
