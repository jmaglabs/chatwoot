require 'rails_helper'

RSpec.describe 'Webmail accounts API', :webmail, type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let!(:inbox) { create(:channel_email, account: account, email: 'sales@acme.test').inbox }
  let!(:other_inbox) { create(:channel_email, account: account, email: 'support@acme.test').inbox }
  let(:path) { webmail_path(account, 'accounts') }

  before do
    create(:inbox_member, user: agent, inbox: inbox)
    create(:inbox, account: account)
    create(:channel_email, account: create(:account))
  end

  it 'rejects unauthenticated requests and users of other accounts' do
    get path, as: :json
    expect(response).to have_http_status(:unauthorized)

    get path, headers: create(:user, account: create(:account)).create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
  end

  it 'lists every email inbox of the account for administrators with Entrada unread counts' do
    2.times { create_webmail_thread(inbox: inbox) }
    create_webmail_thread(inbox: inbox, read: true)
    create_webmail_thread(inbox: inbox, status: :resolved)
    MailboxThreadState.move!(conversation: create_webmail_thread(inbox: inbox), folder: 'spam')
    create_webmail_thread(inbox: other_inbox, status: :snoozed)

    get path, headers: admin.create_new_auth_token, as: :json

    expected = [
      { 'id' => inbox.id, 'name' => inbox.name, 'email' => 'sales@acme.test', 'unread_count' => 2, 'needs_reconnect' => false,
        'remote_folders' => false },
      { 'id' => other_inbox.id, 'name' => other_inbox.name, 'email' => 'support@acme.test', 'unread_count' => 1, 'needs_reconnect' => false,
        'remote_folders' => false }
    ].sort_by { |item| [item['name'], item['id']] }

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['payload']).to eq(expected)
    expect(response.parsed_body['meta']).to eq('total_unread' => 3, 'can_connect' => true)
  end

  it 'lists only member inboxes for agents and hides the connect action' do
    create_webmail_thread(inbox: other_inbox)

    get path, headers: agent.create_new_auth_token, as: :json

    expect(response.parsed_body['payload'].pluck('id')).to eq([inbox.id])
    expect(response.parsed_body['meta']).to eq('total_unread' => 0, 'can_connect' => false)
  end

  it 'adds the last IMAP sync of IMAP inboxes only' do
    imap = create(:channel_email, :imap_email, account: account).inbox
    travel_to(Time.zone.parse('2026-12-16 13:00:00 UTC')) { Webmail::SyncStatus.record_success(imap) }
    %w[13:05:00 13:07:00 13:11:00].each do |time|
      travel_to(Time.zone.parse("2026-12-16 #{time} UTC")) { Webmail::SyncStatus.record_failure(imap, 'auth') }
    end

    get path, headers: admin.create_new_auth_token, as: :json

    items = response.parsed_body['payload'].index_by { |item| item['id'] }
    expect(items[imap.id]['sync']).to eq(
      'last_success_at' => Time.zone.parse('2026-12-16 13:00:00 UTC').to_i,
      'last_error_at' => Time.zone.parse('2026-12-16 13:11:00 UTC').to_i,
      'error' => 'auth',
      'failing_since' => Time.zone.parse('2026-12-16 13:05:00 UTC').to_i,
      'next_attempt_at' => Time.zone.parse('2026-12-16 13:19:00 UTC').to_i
    )
    expect(items[inbox.id]).not_to have_key('sync')
  ensure
    Redis::Alfred.delete(format(Webmail::SyncStatus::KEY, inbox_id: imap.id)) if imap
  end

  it 'keeps a passing failure of the IMAP sync to itself' do
    imap = create(:channel_email, :imap_email, account: account).inbox
    travel_to(Time.zone.parse('2026-12-16 13:00:00 UTC')) { Webmail::SyncStatus.record_success(imap) }
    travel_to(Time.zone.parse('2026-12-16 13:05:00 UTC')) { Webmail::SyncStatus.record_failure(imap, 'auth') }

    get path, headers: admin.create_new_auth_token, as: :json

    sync = response.parsed_body['payload'].find { |item| item['id'] == imap.id }['sync']
    expect(sync).to eq(
      'last_success_at' => Time.zone.parse('2026-12-16 13:00:00 UTC').to_i,
      'last_error_at' => nil, 'error' => nil, 'failing_since' => nil, 'next_attempt_at' => nil
    )
  ensure
    Redis::Alfred.delete(format(Webmail::SyncStatus::KEY, inbox_id: imap.id)) if imap
  end

  it 'flags inboxes that need a new sign-in' do
    legacy_google = create(:channel_email, :imap_email, account: account).inbox
    imap = create(:channel_email, account: account, imap_enabled: true, imap_address: 'imap.acme.test').inbox
    imap.channel.prompt_reauthorization!

    get path, headers: admin.create_new_auth_token, as: :json

    flags = response.parsed_body['payload'].to_h { |item| [item['id'], item['needs_reconnect']] }
    expect(flags).to include(legacy_google.id => true, imap.id => true, inbox.id => false)
  ensure
    imap&.channel&.reauthorized!
  end

  it 'offers the folders of the provider to who reads whole inboxes with IMAP' do
    imap = create(:channel_email, :imap_email, account: account).inbox
    create(:inbox_member, user: agent, inbox: imap)

    get path, headers: agent.create_new_auth_token, as: :json
    expect(response.parsed_body['payload'].to_h { |item| item.values_at('id', 'remote_folders') }).to eq(inbox.id => false, imap.id => true)

    role = create(:custom_role, account: account, permissions: %w[conversation_participating_manage webmail_view])
    agent.account_users.first.update!(custom_role: role)
    get path, headers: agent.create_new_auth_token, as: :json
    expect(response.parsed_body['payload'].pluck('remote_folders')).to eq([false, false])
  end
end
