module WebmailSpecHelpers
  WEBMAIL_THREAD_DEFAULTS = {
    status: :open, incoming: true, outgoing: false, read: false, subject: 'Hello there', content: 'Message body'
  }.freeze

  # Builds an email thread with optional incoming/outgoing messages.
  # Messages are dated in the past so `read: true` marks every message as seen.
  def create_webmail_thread(inbox:, contact: nil, at: 1.hour.ago, **options)
    options.assert_valid_keys(*WEBMAIL_THREAD_DEFAULTS.keys)
    options = WEBMAIL_THREAD_DEFAULTS.merge(options)
    contact ||= create(:contact, :with_email, account: inbox.account)
    conversation = create(:conversation, account: inbox.account, inbox: inbox, contact: contact,
                                         contact_inbox: create(:contact_inbox, contact: contact, inbox: inbox),
                                         agent_last_seen_at: options[:read] ? Time.current : nil,
                                         additional_attributes: { 'mail_subject' => options[:subject] })
    add_webmail_messages(conversation, options, at)
    conversation.update!(status: options[:status]) unless conversation.status == options[:status].to_s
    conversation.reload
  end

  def webmail_path(account, path)
    "/api/v1/accounts/#{account.id}/webmail/#{path}"
  end

  # Every email inbox of the example talks to this server.
  def fake_mail_server
    FakeImap.new.tap { |imap| allow(SafeMailServer::ImapClient).to receive(:new).and_return(imap) }
  end

  # Key of the problem a Webmail::Remote service reports in the block.
  def remote_error_key
    yield
    nil
  rescue StandardError => e
    raise unless e.is_a?(Webmail::Remote::Error)

    e.key
  end

  def payload_ids
    response.parsed_body['payload'].pluck('id')
  end

  private

  def add_webmail_messages(conversation, options, at)
    attributes = { account: conversation.account, inbox: conversation.inbox, conversation: conversation }
    if options[:incoming]
      create(:message, **attributes, sender: conversation.contact, message_type: :incoming, content: options[:content], created_at: at)
    end
    return unless options[:outgoing]

    create(:message, **attributes, message_type: :outgoing, content: "Re: #{options[:content]}", created_at: at + 1.minute)
  end
end

RSpec.configure do |config|
  config.include WebmailSpecHelpers, :webmail
end
