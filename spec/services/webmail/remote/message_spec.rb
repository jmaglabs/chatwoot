require 'rails_helper'

RSpec.describe Webmail::Remote::Message, :webmail do
  let(:imap) { fake_mail_server }
  let(:inbox) { create(:channel_email, :microsoft_email).inbox }
  let(:folder) { Webmail::Remote::FolderList.new(inbox).find!(Digest::SHA256.hexdigest('Projects').first(16)) }
  let(:picture) { Rails.root.join('spec/assets/avatar.png').binread }

  before { imap.add_folder('Projects') }

  def open_email(id)
    described_class.new(inbox, folder, id).load
  end

  def email_with_files
    mail = Mail.new(from: 'Ana <ana@example.com>', reply_to: 'team@example.com', to: 'support@example.com', cc: 'boss@example.com', subject: 'Files')
    mail.attachments.inline['logo.png'] = picture
    mail.attachments['relatório.pdf'] = 'pdf content'
    mail.html_part = Mail::Part.new(content_type: 'text/html; charset=UTF-8', body: "<p>Olá</p><img src=\"cid:#{mail.attachments.first.cid}\">")
    mail.to_s
  end

  it 'gives the email in the shape of a conversation message, without saving anything' do
    id = imap.add_email('Projects', raw: email_with_files, date: Time.zone.at(1_700_000_000))

    payload = nil
    expect { payload = open_email(id).payload }.to not_change(Message, :count).and not_change(ActiveStorage::Blob, :count)

    expect(payload).to include(id: id, message_type: 0, created_at: 1_700_000_000, unread: true, attachments: [],
                               sender: { name: 'Ana', email: 'ana@example.com' })
    expect(payload[:content_attributes][:email]).to include(from: ['ana@example.com'], cc: ['boss@example.com'], subject: 'Files')
    expect(payload[:remote_attachments]).to eq([{ index: 1, name: 'relatório.pdf', size: 11, content_type: 'application/pdf' }])
  end

  it 'puts the images of the text inside it' do
    html = open_email(imap.add_email('Projects', raw: email_with_files)).payload.dig(:content_attributes, :email, :html_content, :full)

    expect(html).to include("data:image/png;base64,#{Base64.strict_encode64(picture)}")
    expect(html).not_to include('cid:')
  end

  it 'keeps in the attachments an image that is too big to go inside the text' do
    stub_const("#{described_class}::MAX_INLINE_IMAGES", 10)

    expect(open_email(imap.add_email('Projects', raw: email_with_files)).payload[:remote_attachments].pluck(:name)).to eq(%w[logo.png relatório.pdf])
  end

  it 'gives the content of one file' do
    email = open_email(imap.add_email('Projects', raw: email_with_files))

    expect(email.file(1)).to eq(filename: 'relatório.pdf', content: 'pdf content')
    expect(remote_error_key { email.file(9) }).to eq(:remote_message_missing)
  end

  it 'reads without marking the email as read' do
    open_email(imap.add_email('Projects'))

    expect(imap.count(:examine)).to eq(1)
    expect(imap.commands.last(4).map(&:last)).to eq([%w[UID FLAGS INTERNALDATE RFC822.SIZE], 'BODY.PEEK[]', :logout, :disconnect])
  end

  it 'does not read an email that is too big' do
    id = imap.add_email('Projects', size: 40.megabytes)

    expect(remote_error_key { open_email(id) }).to eq(:remote_message_too_big)
    expect(imap.commands.map(&:last)).not_to include('BODY.PEEK[]')
  end

  it 'does not open another email when the folder changed' do
    id = imap.add_email('Projects')
    expect(remote_error_key { open_email('7-999') }).to eq(:remote_message_missing)

    imap.folders['Projects'].uid_validity = 8
    expect(remote_error_key { open_email(id) }).to eq(:remote_message_missing)
  end

  it 'answers in valid text whatever the email has' do
    raw = "From: ana@example.com\r\nSubject: caf\xE9\r\nContent-Type: text/plain; charset=unknown-8bit\r\n\r\nol\xE1 \x00 fim\r\n".b

    json = open_email(imap.add_email('Projects', raw: raw)).payload.to_json

    expect(json).to be_valid_encoding
    expect(json).to include('fim')
  end

  it 'knows what this account sent' do
    sent = imap.add_email('Projects', from: "Me <#{inbox.channel.email.upcase}>")
    received = imap.add_email('Projects')

    expect(open_email(sent)).to be_sent_by_inbox
    expect(open_email(received)).not_to be_sent_by_inbox
  end
end
