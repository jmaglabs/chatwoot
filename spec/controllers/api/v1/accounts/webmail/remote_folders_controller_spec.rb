require 'rails_helper'

RSpec.describe 'Webmail provider folders API', :webmail, type: :request do
  let(:imap) { fake_mail_server }
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:channel_email, :microsoft_email, account: account).inbox }
  let(:folder_id) { Digest::SHA256.hexdigest('Projects').first(16) }
  let(:folder_path) { "remote_folders/#{folder_id}/messages" }

  before do
    create(:inbox_member, user: agent, inbox: inbox)
    imap.add_folder('Projects')
  end

  def ask(path, user: agent, **params)
    get webmail_path(account, path), params: { inbox_id: inbox.id, **params }, headers: user.create_new_auth_token
  end

  def bring(id, user: agent)
    post webmail_path(account, "#{folder_path}/#{id}/conversation"), params: { inbox_id: inbox.id }, headers: user.create_new_auth_token, as: :json
  end

  def with_role(*permissions)
    create(:user, account: account, role: :agent).tap do |user|
      create(:inbox_member, user: user, inbox: inbox)
      role = create(:custom_role, account: account, permissions: permissions)
      user.account_users.find_by(account: account).update!(custom_role: role)
    end
  end

  it 'lists the folders at once and counts them when asked' do
    imap.add_email('Projects')

    ask 'remote_folders'
    expect(response.parsed_body).to eq(
      'payload' => [{ 'id' => folder_id, 'name' => 'Projects', 'role' => nil, 'level' => 0, 'selectable' => true,
                      'unread_count' => nil, 'total_count' => nil }],
      'meta' => { 'counts_pending' => true }
    )

    ask 'remote_folders', counts: true
    expect(response.parsed_body['payload'].first).to include('unread_count' => 1, 'total_count' => 1)
    expect(response.parsed_body['meta']).to eq('counts_pending' => false)
  end

  it 'lists, opens and downloads the emails of a folder' do
    mail = Mail.new(from: 'ana@example.com', subject: 'Budget', message_id: '<one@example.com>')
    mail.text_part = Mail::Part.new(body: 'Hello')
    mail.attachments['orçamento.html'] = '<b>x</b>'
    id = imap.add_email('Projects', raw: mail.to_s)

    ask folder_path
    expect(payload_ids).to eq([id])
    expect(response.parsed_body['meta']).to eq('total' => 1, 'page' => 1, 'per_page' => 25, 'approximate_order' => false, 'searched_terms' => nil)

    ask "#{folder_path}/#{id}"
    expect(response.parsed_body['payload']).to include('id' => id, 'content' => 'Hello')
    expect(response.parsed_body['meta']).to eq('can_open' => true)

    ask "#{folder_path}/#{id}/attachments/0"
    expect(response.body).to eq('<b>x</b>')
    expect(response.headers['Content-Type']).to eq('application/octet-stream')
    expect(response.headers['Content-Disposition']).to start_with('attachment;')
  end

  it 'opens a conversation to answer the email' do
    id = imap.add_email('Projects')

    2.times do
      bring(id)
      expect(response).to have_http_status(:ok)
      message = inbox.messages.incoming.first
      expect(response.parsed_body).to eq('conversation_id' => message.conversation.display_id, 'message_id' => message.id)
    end
    expect(inbox.conversations.count).to eq(1)
  end

  it 'does not offer to answer what the account itself sent, unless it is already here' do
    id = imap.add_email('Projects', from: inbox.channel.email, message_id: 'sent@example.com')
    ask "#{folder_path}/#{id}"
    expect(response.parsed_body['meta']).to eq('can_open' => false)

    create_webmail_thread(inbox: inbox).messages.first.update!(source_id: 'sent@example.com')
    ask "#{folder_path}/#{id}"
    expect(response.parsed_body['meta']).to eq('can_open' => true)
  end

  it 'explains the problems of the provider' do
    ask 'remote_folders/0000000000000000/messages'
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body).to eq('error' => I18n.t('webmail.errors.remote_folder_missing'), 'code' => 'remote_folder_missing')

    allow(SafeMailServer::ImapClient).to receive(:new).and_raise(Net::OpenTimeout, 'secret.example.com')
    ask folder_path
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['code']).to eq('remote_unavailable')
    expect(response.body).not_to include('secret')
  end

  it 'is closed to who does not read the whole inbox' do
    id = imap.add_email('Projects')
    stranger = create(:user, account: account, role: :agent)
    ask 'remote_folders', user: stranger
    expect(response).to have_http_status(:not_found)

    only_their_own = with_role('conversation_participating_manage', 'webmail_view', 'conversation_reply')
    ['remote_folders', folder_path, "#{folder_path}/#{id}", "#{folder_path}/#{id}/attachments/0"].each do |path|
      ask path, user: only_their_own
      expect(response).to have_http_status(:unauthorized)
    end
    bring(id, user: only_their_own)
    expect(response).to have_http_status(:unauthorized)
    expect(imap.commands).to be_empty
  end

  it 'does not bring emails for who cannot answer' do
    id = imap.add_email('Projects')
    reader = with_role('conversation_manage', 'webmail_view')

    ask folder_path, user: reader
    expect(response).to have_http_status(:ok)
    bring(id, user: reader)
    expect(response).to have_http_status(:unauthorized)
    expect(inbox.conversations.count).to eq(0)
  end

  it 'does not reach an inbox of another account or that is not email' do
    other = create(:channel_email, :microsoft_email).inbox
    ask 'remote_folders', user: create(:user, account: account, role: :administrator), inbox_id: other.id
    expect(response).to have_http_status(:not_found)
  end
end
