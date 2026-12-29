# Brings one email of the provider's folders into Chatwoot, so it can be
# answered or forwarded like any other. An email that is already here only
# opens its conversation.
class Webmail::Remote::OpenConversation
  def initialize(inbox:, user:, remote_message:)
    @inbox = inbox
    @user = user
    @remote_message = remote_message
  end

  # The message of the conversation to open.
  def perform
    raise Webmail::Remote::Error, :remote_cannot_open if message_id.blank?

    saved_message || import
  end

  def saved_message
    return if message_id.blank?

    @inbox.messages.find_by(source_id: message_id)
  end

  private

  def message_id
    @message_id ||= Webmail::Remote::Text.clean(@remote_message.mail.message_id)
  end

  # The email and who answers it are saved together: by the time the AI agents
  # and the bots look at the conversation, it already has a person.
  def import
    raise Webmail::Remote::Error, :remote_sent_by_inbox if @remote_message.sent_by_inbox?

    ActiveRecord::Base.transaction do
      mailbox = Imap::ImapMailbox.new
      mailbox.assignee = @user
      mailbox.process(quiet_mail, @inbox.channel)
      take(mailbox.conversation) if mailbox.conversation
      saved_message
    end || raise(Webmail::Remote::Error, :remote_cannot_open)
  end

  # Nobody wrote just now: marked like an automatic email, it gets no greeting,
  # out-of-office message, chatbot or automation in return.
  def quiet_mail
    @remote_message.mail.tap do |mail|
      mail.header['X-Autoreply'] = nil
      mail.header['X-Autoreply'] = 'yes'
    end
  end

  # Someone else already answering keeps the conversation. Changes the object the
  # new message holds: what runs after the save sees it open and with a person.
  def take(conversation)
    conversation.skip_auto_assignment = true
    conversation.assignee ||= @user
    conversation.status = :open
    conversation.save!
  end
end
