require 'rails_helper'

RSpec.describe 'Webmail folders API', :webmail, type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:channel_email, account: account).inbox }
  let(:other_inbox) { create(:channel_email, account: account).inbox }
  let(:path) { webmail_path(account, 'folders') }

  before do
    create(:inbox_member, user: agent, inbox: inbox)
    create(:label, account: account, title: 'vip', color: '#FF00AA', description: 'Important')
    create(:label, account: create(:account), title: 'elsewhere')
  end

  it 'rejects unauthenticated requests' do
    get path, as: :json
    expect(response).to have_http_status(:unauthorized)
  end

  it 'returns folder counts for the visible inboxes and the account labels' do
    create_webmail_thread(inbox: inbox)
    create_webmail_thread(inbox: inbox, read: true)
    create_webmail_thread(inbox: other_inbox)
    MailboxThreadState.move!(conversation: create_webmail_thread(inbox: inbox), folder: 'spam')
    MailboxThreadState.move!(conversation: create_webmail_thread(inbox: other_inbox), folder: 'spam')
    create(:mailbox_draft, account: account, user: agent)
    create(:mailbox_draft, account: account, user: admin)

    get path, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['counts']).to eq('inbox_unread' => 1, 'drafts' => 1, 'spam' => 1)
    expect(response.parsed_body['labels']).to eq([{ 'id' => Label.find_by(title: 'vip').id, 'title' => 'vip', 'color' => '#FF00AA',
                                                    'description' => 'Important' }])

    get path, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['counts']).to eq('inbox_unread' => 2, 'drafts' => 1, 'spam' => 2)
  end

  it 'narrows the counts to one inbox' do
    create_webmail_thread(inbox: inbox)
    create_webmail_thread(inbox: other_inbox)
    create(:mailbox_draft, account: account, user: admin, inbox: other_inbox)
    create(:mailbox_draft, account: account, user: admin)

    get path, params: { inbox_id: other_inbox.id }, headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body['counts']).to eq('inbox_unread' => 1, 'drafts' => 1, 'spam' => 0)
  end

  it 'returns 404 for an inbox the agent cannot access' do
    get path, params: { inbox_id: other_inbox.id }, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
  end
end
