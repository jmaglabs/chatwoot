require 'rails_helper'

RSpec.describe 'Webmail bulk thread actions API', :webmail, type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:channel_email, account: account).inbox }
  let(:other_inbox) { create(:channel_email, account: account).inbox }
  let(:path) { webmail_path(account, 'threads/bulk') }
  let(:thread) { create_webmail_thread(inbox: inbox) }
  let(:hidden_thread) { create_webmail_thread(inbox: other_inbox) }

  before { create(:inbox_member, user: agent, inbox: inbox) }

  def bulk(action, ids: [thread.display_id], user: agent, **extra)
    post path, params: { ids: ids, action: action, **extra }, headers: user.create_new_auth_token, as: :json
  end

  it 'rejects unauthenticated requests and users of other accounts' do
    post path, params: { ids: [thread.display_id], action: 'read' }, as: :json
    expect(response).to have_http_status(:unauthorized)

    bulk('read', user: create(:user, account: create(:account)))
    expect(response).to have_http_status(:unauthorized)
  end

  it 'marks threads as read and unread with the conversation last seen timestamps' do
    bulk('read')

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['updated']).to eq(1)
    expect(account.conversations.with_unread_messages).not_to include(thread)

    bulk('unread')
    expect(account.conversations.with_unread_messages).to include(thread)
  end

  it 'also accepts the action as bulk_action' do
    post path, params: { ids: [thread.display_id], bulk_action: 'read' }, headers: agent.create_new_auth_token, as: :json

    expect(response.parsed_body['updated']).to eq(1)
    expect(thread.reload.agent_last_seen_at).to be_present
  end

  it 'stars and unstars only for the current user' do
    create(:mailbox_star, account: account, user: admin, conversation: thread)

    bulk('star')
    bulk('star')
    expect(MailboxStar.where(conversation: thread).pluck(:user_id)).to contain_exactly(admin.id, agent.id)

    bulk('unstar')
    expect(MailboxStar.where(conversation: thread).pluck(:user_id)).to eq([admin.id])
  end

  it 'archives by resolving and moves back to Entrada by reopening' do
    bulk('archive')
    expect(thread.reload).to be_resolved

    bulk('unarchive')
    expect(thread.reload).to be_open
  end

  it 'moves threads to Lixeira and restores them without deleting anything' do
    bulk('trash')

    state = MailboxThreadState.find_by(conversation: thread)
    expect(state).to have_attributes(folder: 'trash', moved_by_id: agent.id, account_id: account.id)

    bulk('not_spam')
    expect(state.reload.folder).to eq('trash')

    bulk('restore')
    expect(MailboxThreadState.exists?(conversation_id: thread.id)).to be(false)
    expect(Conversation.exists?(thread.id)).to be(true)
  end

  it 'marks threads as spam and back' do
    bulk('spam')
    expect(MailboxThreadState.find_by(conversation: thread).folder).to eq('spam')

    bulk('restore')
    expect(MailboxThreadState.find_by(conversation: thread).folder).to eq('spam')

    bulk('not_spam')
    expect(MailboxThreadState.exists?(conversation_id: thread.id)).to be(false)
  end

  it 'moves a spam thread to the trash and keeps one state per thread' do
    bulk('spam')
    bulk('trash')

    expect(MailboxThreadState.where(conversation: thread).pluck(:folder)).to eq(['trash'])
  end

  it 'adds and removes existing labels' do
    create(:label, account: account, title: 'billing')
    create(:label, account: account, title: 'vip')
    thread.update_labels(['vip'])

    bulk('add_labels', labels: %w[Billing vip])
    expect(thread.reload.label_list).to contain_exactly('billing', 'vip')

    bulk('remove_labels', labels: ['vip'])
    expect(thread.reload.label_list).to eq(['billing'])
  end

  it 'rejects unknown or missing labels' do
    bulk('add_labels', labels: ['does-not-exist'])
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['error']).to eq(I18n.t('webmail.errors.invalid_labels'))

    bulk('add_labels')
    expect(response).to have_http_status(:unprocessable_content)
  end

  it 'rejects unknown actions and empty selections' do
    bulk('destroy')
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['error']).to eq(I18n.t('webmail.errors.invalid_action'))

    bulk('read', ids: [])
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['error']).to eq(I18n.t('webmail.errors.missing_threads'))
  end

  it 'ignores threads outside the user inboxes and non email conversations' do
    chat = create(:conversation, account: account, inbox: create(:inbox, account: account))
    create(:inbox_member, user: agent, inbox: chat.inbox)

    bulk('trash', ids: [thread.display_id, hidden_thread.display_id, chat.display_id])

    expect(response.parsed_body['updated']).to eq(1)
    expect(MailboxThreadState.pluck(:conversation_id)).to eq([thread.id])
  end

  it 'lets administrators act on every email inbox' do
    bulk('archive', ids: [thread.display_id, hidden_thread.display_id], user: admin)

    expect(response.parsed_body['updated']).to eq(2)
    expect(hidden_thread.reload).to be_resolved
  end
end
