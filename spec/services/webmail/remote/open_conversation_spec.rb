require 'rails_helper'

RSpec.describe Webmail::Remote::OpenConversation, :webmail do
  let(:imap) { fake_mail_server }
  let(:account) { create(:account) }
  let(:inbox) { create(:channel_email, :microsoft_email, account: account).inbox }
  let(:user) { create(:user, account: account, role: :agent) }
  let(:folder) { Webmail::Remote::FolderList.new(inbox).find!(Digest::SHA256.hexdigest('Projects').first(16)) }

  before { imap.add_folder('Projects') }

  def open_conversation(**email)
    id = imap.add_email('Projects', **email)
    described_class.new(inbox: inbox, user: user, remote_message: Webmail::Remote::Message.new(inbox, folder, id).load).perform
  end

  it 'brings only that email, with its files, assigned to who asked' do
    mail = Mail.new(from: 'Ana <ana@example.com>', to: 'support@example.com', subject: 'Budget', message_id: '<one@example.com>')
    mail.text_part = Mail::Part.new(body: 'Hello')
    mail.attachments['budget.pdf'] = 'pdf content'
    imap.add_email('Projects', subject: 'Another')

    message = open_conversation(raw: mail.to_s)

    expect(inbox.messages.pluck(:source_id)).to eq(['one@example.com'])
    expect(message.attachments.count).to eq(1)
    expect(message.conversation).to have_attributes(assignee: user, status: 'open')
    expect(message.conversation.contact.email).to eq('ana@example.com')
    expect(message.conversation.additional_attributes['mail_subject']).to eq('Budget')
  end

  it 'opens the conversation of an email that is already here, as it is' do
    conversation = create_webmail_thread(inbox: inbox, status: :resolved)
    message = conversation.messages.first
    message.update!(source_id: 'one@example.com')

    expect(open_conversation(message_id: 'one@example.com')).to eq(message)
    expect(inbox.conversations.count).to eq(1)
    expect(conversation.reload).to have_attributes(status: 'resolved', assignee: nil)
  end

  it 'joins the conversation the email answers and keeps who takes care of it' do
    conversation = create_webmail_thread(inbox: inbox)
    conversation.messages.first.update!(source_id: 'one@example.com')
    conversation.update!(assignee: create(:user, account: account))
    raw = "In-Reply-To: <one@example.com>\r\n#{imap.email_text(subject: 'Re: Hello', message_id: 'two@example.com')}"

    message = open_conversation(raw: raw)

    expect(message.conversation).to eq(conversation)
    expect(conversation.reload.assignee).not_to eq(user)
  end

  context 'when the inbox gives conversations to who is online' do
    let(:colleague) { create(:user, account: account, role: :agent) }
    let(:reply) { "In-Reply-To: <one@example.com>\r\n#{imap.email_text(subject: 'Re: Hello', message_id: 'two@example.com')}" }

    before do
      inbox.update!(enable_auto_assignment: true)
      create(:inbox_member, inbox: inbox, user: colleague)
      allow(OnlineStatusTracker).to receive(:get_available_users).and_return(colleague.id.to_s => 'online')
    end

    def resolved_thread(assignee: nil)
      create_webmail_thread(inbox: inbox).tap do |conversation|
        conversation.messages.first.update!(source_id: 'one@example.com')
        conversation.update!(status: :resolved, assignee: assignee)
      end
    end

    it 'gives the colleague what arrives by itself' do
      Imap::ImapMailbox.new.process(Mail.read_from_string(imap.email_text(message_id: 'one@example.com')), inbox.channel)

      expect(inbox.conversations.last.assignee).to eq(colleague)
    end

    it 'gives a new conversation to who asked, member of the inbox or not' do
      expect(open_conversation(message_id: 'one@example.com').conversation.reload).to have_attributes(assignee: user, status: 'open')

      create(:inbox_member, inbox: inbox, user: user)
      expect(open_conversation(message_id: 'two@example.com').conversation.reload).to have_attributes(assignee: user, status: 'open')
    end

    it 'gives a resolved conversation without anyone to who asked' do
      conversation = resolved_thread

      expect(open_conversation(raw: reply).conversation).to eq(conversation)
      expect(conversation.reload).to have_attributes(assignee: user, status: 'open')
    end

    it 'keeps who took care of a resolved conversation, even outside the inbox' do
      previous = create(:user, account: account)
      conversation = resolved_thread(assignee: previous)

      open_conversation(raw: reply)
      expect(conversation.reload).to have_attributes(assignee: previous, status: 'open')
    end
  end

  it 'sends no greeting or out-of-office message for an old email' do
    inbox.update!(greeting_enabled: true, greeting_message: 'Welcome', working_hours_enabled: true, out_of_office_message: 'Closed')
    inbox.working_hours.update_all(closed_all_day: true, open_all_day: false) # rubocop:disable Rails/SkipsModelValidations

    stub_request(:get, /gravatar|favicons/).to_return(status: 404)
    message = nil
    perform_enqueued_jobs { message = open_conversation }

    expect(message.conversation.messages.where.not(message_type: :activity)).to eq([message])
  end

  it 'does not turn the address of the account into a contact' do
    expect(remote_error_key { open_conversation(from: inbox.channel.email) }).to eq(:remote_sent_by_inbox)
    expect(account.contacts.count).to eq(0)
  end

  it 'explains when the email cannot be answered' do
    no_id = "From: ana@example.com\r\nSubject: Hi\r\n\r\nHello"
    no_sender = "Message-ID: <a@example.com>\r\nSubject: Hi\r\n\r\nHello"

    [no_id, no_sender].each do |raw|
      expect(remote_error_key { open_conversation(raw: raw) }).to eq(:remote_cannot_open)
    end
    expect(inbox.conversations.count).to eq(0)
  end
end
