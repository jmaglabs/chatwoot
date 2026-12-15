require 'rails_helper'

RSpec.describe 'Webmail drafts API', :webmail, type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:channel_email, account: account).inbox }
  let(:other_inbox) { create(:channel_email, account: account).inbox }
  let(:path) { webmail_path(account, 'drafts') }

  before { create(:inbox_member, user: agent, inbox: inbox) }

  def auth(user = agent)
    user.create_new_auth_token
  end

  it 'rejects unauthenticated requests and users of other accounts' do
    get path, as: :json
    expect(response).to have_http_status(:unauthorized)

    get path, headers: auth(create(:user, account: create(:account))), as: :json
    expect(response).to have_http_status(:unauthorized)
  end

  it 'creates and shows a new email draft' do
    post path, params: { mode: 'new', inbox_id: inbox.id, to_emails: 'a@example.com, b@example.com', cc_emails: ['c@example.com'],
                         subject: 'Plan', content: 'Draft body' }, headers: auth, as: :json

    expect(response).to have_http_status(:ok)
    draft = MailboxDraft.find(response.parsed_body['id'])
    expect(draft).to have_attributes(user_id: agent.id, account_id: account.id, inbox_id: inbox.id, mode: 'new',
                                     to_emails: %w[a@example.com b@example.com], cc_emails: ['c@example.com'])

    get "#{path}/#{draft.id}", headers: auth, as: :json
    expect(response.parsed_body).to include('subject' => 'Plan', 'content' => 'Draft body', 'inbox_name' => inbox.name,
                                            'snippet' => 'Draft body')
  end

  it 'lists only the current user drafts, newest first, with filters' do
    older = create(:mailbox_draft, account: account, user: agent, inbox: inbox, updated_at: 2.days.ago)
    newer = create(:mailbox_draft, account: account, user: agent)
    create(:mailbox_draft, account: account, user: admin)
    create(:mailbox_draft, user: create(:user, account: create(:account)))

    get path, headers: auth, as: :json
    expect(response.parsed_body['payload'].pluck('id')).to eq([newer.id, older.id])
    expect(response.parsed_body['meta']).to include('total' => 2, 'page' => 1)

    get path, params: { inbox_id: inbox.id }, headers: auth, as: :json
    expect(response.parsed_body['payload'].pluck('id')).to eq([older.id])
  end

  it 'filters drafts of a thread' do
    thread = create_webmail_thread(inbox: inbox)
    reply = create(:mailbox_draft, account: account, user: agent, mode: 'reply', conversation: thread)
    create(:mailbox_draft, account: account, user: agent)

    get path, params: { conversation_id: thread.display_id }, headers: auth, as: :json

    expect(response.parsed_body['payload'].pluck('id')).to eq([reply.id])
    expect(response.parsed_body['payload'].first).to include('conversation_id' => thread.display_id, 'inbox_id' => inbox.id)
  end

  it 'saves reply and forward drafts on threads the user can access' do
    thread = create_webmail_thread(inbox: inbox)
    message = thread.messages.first

    post path, params: { mode: 'reply_all', conversation_id: thread.display_id, content: 'Thanks' }, headers: auth, as: :json
    expect(response.parsed_body).to include('mode' => 'reply_all', 'conversation_id' => thread.display_id, 'inbox_id' => inbox.id)

    post path, params: { mode: 'forward', conversation_id: thread.display_id, forwarded_message_id: message.id, to_emails: ['x@example.com'] },
               headers: auth, as: :json
    expect(response.parsed_body).to include('mode' => 'forward', 'forwarded_message_id' => message.id)
  end

  it 'returns 404 for threads, inboxes or messages the user cannot access' do
    hidden = create_webmail_thread(inbox: other_inbox)
    thread = create_webmail_thread(inbox: inbox)

    post path, params: { mode: 'reply', conversation_id: hidden.display_id }, headers: auth, as: :json
    expect(response).to have_http_status(:not_found)

    post path, params: { mode: 'new', inbox_id: other_inbox.id }, headers: auth, as: :json
    expect(response).to have_http_status(:not_found)

    post path, params: { mode: 'forward', conversation_id: thread.display_id, forwarded_message_id: hidden.messages.first.id },
               headers: auth, as: :json
    expect(response).to have_http_status(:not_found)
    expect(MailboxDraft.count).to eq(0)
  end

  it 'rejects invalid drafts' do
    post path, params: { mode: 'archive' }, headers: auth, as: :json
    expect(response).to have_http_status(:unprocessable_content)

    post path, params: { mode: 'reply' }, headers: auth, as: :json
    expect(response).to have_http_status(:unprocessable_content)
    expect(MailboxDraft.count).to eq(0)
  end

  it 'updates a draft, including clearing the sender inbox' do
    draft = create(:mailbox_draft, account: account, user: agent, inbox: inbox, subject: 'Old')

    patch "#{path}/#{draft.id}", params: { subject: 'New', bcc_emails: ['b@example.com'], inbox_id: nil }, headers: auth, as: :json

    expect(response).to have_http_status(:ok)
    expect(draft.reload).to have_attributes(subject: 'New', bcc_emails: ['b@example.com'], inbox_id: nil)
  end

  it 'deletes a draft' do
    draft = create(:mailbox_draft, account: account, user: agent)

    delete "#{path}/#{draft.id}", headers: auth, as: :json

    expect(response).to have_http_status(:ok)
    expect(MailboxDraft.exists?(draft.id)).to be(false)
  end

  it 'keeps drafts private to their author, even for administrators' do
    draft = create(:mailbox_draft, account: account, user: agent, subject: 'Mine')

    get "#{path}/#{draft.id}", headers: auth(admin), as: :json
    expect(response).to have_http_status(:not_found)

    patch "#{path}/#{draft.id}", params: { subject: 'Changed' }, headers: auth(admin), as: :json
    expect(response).to have_http_status(:not_found)

    delete "#{path}/#{draft.id}", headers: auth(admin), as: :json
    expect(response).to have_http_status(:not_found)
    expect(draft.reload.subject).to eq('Mine')
  end
end
