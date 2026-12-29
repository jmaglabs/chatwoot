require 'rails_helper'

RSpec.describe Crm::AdSpend::InstagramLogin, :meta_ads do
  let(:account) { create(:account) }
  let(:connection) { CrmMetaConnection.for(account) }
  let(:login) { described_class.new(account, connection: connection) }
  let(:permissions_url) { "#{MetaAdsHelpers::GRAPH}/me/permissions" }

  before do
    account.enable_features!('crm_ads')
    stub_ad_accounts
  end

  def stub_ad_accounts(*rows)
    stub_request(:get, "#{MetaAdsHelpers::GRAPH}/me/adaccounts").with(query: hash_including({})).to_return(body: { data: rows }.to_json)
  end

  def ad_account_row(id, status: 1)
    { account_id: id, name: "Conta #{id}", currency: 'BRL', timezone_name: 'America/Sao_Paulo', account_status: status }
  end

  def channel(token, **attributes)
    create(:channel_instagram, account: account, auth_type: 'unified_login', access_token: token, **attributes)
  end

  def stub_permissions(token, *names, status: 'granted')
    rows = names.map { |name| { permission: name, status: status } }
    stub_request(:get, permissions_url).with(headers: { 'Authorization' => "Bearer #{token}" }).to_return(body: { data: rows }.to_json)
  end

  it 'uses the login that reads ads and starts reading only the ad accounts already chosen' do
    channel('login_a')
    reader = channel('login_b')
    chosen = create(:crm_ad_account, account: account)
    create(:crm_ad_account, account: account, enabled: false)
    stub_permissions('login_a', 'instagram_basic')
    stub_permissions('login_b', 'instagram_basic', 'ads_read')

    expect { login.check }.to have_enqueued_job(Crm::AdSpend::SyncJob).with(chosen.id).exactly(:once)

    expect(connection).to have_attributes(persisted?: true, ads_login: reader, ads_credential: 'login_b', readable_for_ads?: true)
    expect(login.details).to eq(inbox_id: reader.inbox.id, inbox_name: reader.inbox.name, status: 'ok')
  end

  it 'starts reading the active ad accounts granted in the login when none was ever chosen' do
    channel('login_a')
    stub_permissions('login_a', 'ads_read')
    stub_ad_accounts(ad_account_row('11'), ad_account_row('22', status: 2))

    expect { login.check }.to have_enqueued_job(Crm::AdSpend::SyncJob).exactly(:once)

    expect(CrmAdAccount.where(account_id: account.id).pluck(:external_id, :enabled, :platform)).to eq([['11', true, 'meta']])
  end

  it 'does not turn back on what an administrator turned off' do
    channel('login_a')
    create(:crm_ad_account, account: account, external_id: '11', enabled: false)
    stub_permissions('login_a', 'ads_read')
    stub_ad_accounts(ad_account_row('11'))

    expect { login.check }.not_to have_enqueued_job(Crm::AdSpend::SyncJob)

    expect(CrmAdAccount.enabled).to be_empty
  end

  it 'keeps the login ready when Meta does not list the ad accounts' do
    channel('login_a')
    stub_permissions('login_a', 'ads_read')
    stub_request(:get, "#{MetaAdsHelpers::GRAPH}/me/adaccounts").with(query: hash_including({})).to_return(status: 400, body: meta_ads_error(4))

    login.check

    expect(login.details[:status]).to eq('ok')
    expect(CrmAdAccount.count).to eq(0)
  end

  it 'never turns the Conversions API on' do
    channel('login_a')
    stub_permissions('login_a', 'ads_read')

    login.check

    expect(connection.reload).to have_attributes(enabled: false, token_configured?: false, terms_accepted?: false)
  end

  it 'says when the permission is missing or was declined' do
    channel('login_a')
    stub_permissions('login_a', 'ads_read', status: 'declined')

    login.check

    expect(login.details[:status]).to eq('missing')
    expect(connection.readable_for_ads?).to be(false)
  end

  it 'asks for the reconnection of an expired login' do
    expired = channel('login_a')
    stub_request(:get, permissions_url).to_return(status: 400, body: meta_ads_error(190))

    login.check

    expect(expired.reauthorization_required?).to be(true)
    expect(login.details[:status]).to eq('expired')
    expect(connection.readable_for_ads?).to be(false)
  end

  it 'keeps what was known when Meta does not answer' do
    reader = channel('login_a')
    connection.update!(ads_channel: reader, ads_login_permission: 'ok')
    stub_request(:get, permissions_url).to_timeout

    login.check

    expect(login.details[:status]).to eq('ok')
  end

  [[:to_timeout], [:to_return, { status: 400, body: '{"error":{"code":4,"message":"limit"}}' }]].each do |answer|
    it "keeps the login in use when Meta gives it no answer and another one has no permission (#{answer.first})" do
      reader = channel('login_a')
      channel('login_b')
      connection.update!(ads_channel: reader, ads_login_permission: 'ok')
      stub_request(:get, permissions_url).with(headers: { 'Authorization' => 'Bearer login_a' }).public_send(*answer)
      stub_permissions('login_b', 'instagram_basic')

      login.check

      expect(connection.reload).to have_attributes(ads_login: reader, ads_login_permission: 'ok')
    end
  end

  it 'still moves to another login that reads ads when the one in use, without the permission, has no answer' do
    channel('login_a').then { |item| connection.update!(ads_channel: item, ads_login_permission: 'missing') }
    reader = channel('login_b')
    stub_request(:get, permissions_url).with(headers: { 'Authorization' => 'Bearer login_a' }).to_timeout
    stub_permissions('login_b', 'ads_read')

    login.check

    expect(connection.reload).to have_attributes(ads_login: reader, ads_login_permission: 'ok')
  end

  it 'leaves a pasted token that reads ads in charge' do
    channel('login_a')
    create(:crm_meta_connection, :configured, account: account, ads_permission: 'ok')
    stub_permissions('login_a', 'ads_read')

    expect { login.check }.not_to have_enqueued_job(Crm::AdSpend::SyncJob)

    expect(connection.ads_credential).to eq(connection.access_token)
    expect(login.details).to be_nil
  end

  it 'takes over from a pasted token that does not read ads' do
    channel('login_a')
    create(:crm_meta_connection, :configured, account: account, ads_permission: 'missing')
    stub_permissions('login_a', 'ads_read')

    login.check

    expect(connection.ads_credential).to eq('login_a')
  end

  it 'asks Meta nothing for the old login, for an inbox of another account or with the Ads module off' do
    create(:channel_instagram, account: account)
    create(:channel_instagram, auth_type: 'unified_login')
    login.check
    expect(login.details).to be_nil

    channel('login_a')
    account.disable_features!('crm_ads')
    described_class.new(account).check

    expect(a_request(:any, /graph\.facebook\.com/)).not_to have_been_made
    expect(CrmMetaConnection.count).to eq(0)
  end
end
