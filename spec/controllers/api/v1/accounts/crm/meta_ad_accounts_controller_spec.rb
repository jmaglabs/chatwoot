require 'rails_helper'

RSpec.describe 'CRM Meta ad accounts', :meta_ads, type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:connection_url) { "/api/v1/accounts/#{account.id}/crm/meta_connection" }
  let(:url) { "#{connection_url}/ad_accounts" }
  let(:graph_accounts) { "#{MetaAdsHelpers::GRAPH}/me/adaccounts" }

  def stub_accounts(*ids)
    rows = ids.map { |id| { account_id: id, name: "Conta #{id}", currency: 'BRL', timezone_name: 'America/Sao_Paulo', account_status: 1 } }
    stub_request(:get, graph_accounts).with(query: hash_including({})).to_return(body: { data: rows }.to_json)
  end

  def choose(*ids, user: admin)
    patch url, params: { ids: ids }, headers: user.create_new_auth_token, as: :json
  end

  def message
    response.parsed_body['message']
  end

  context 'with the Instagram login instead of a token' do
    let(:channel) { create(:channel_instagram, account: account, auth_type: 'unified_login', access_token: 'login_secret') }

    before { create(:crm_meta_connection, account: account, ads_channel: channel, ads_login_permission: 'ok') }

    it 'lists and saves the ad accounts shared in the login' do
      stub_accounts('1', '2').with(headers: { 'Authorization' => 'Bearer login_secret' })

      expect { choose('2') }.to have_enqueued_job(Crm::AdSpend::SyncJob).exactly(:once)

      expect(response).to have_http_status(:ok)
      expect(CrmAdAccount.sole).to have_attributes(account_id: account.id, external_id: '2', enabled: true)
      expect(response.body).not_to include('login_secret')
    end

    it 'asks for the reconnection when Meta refuses the login' do
      stub_request(:get, graph_accounts).with(query: hash_including({})).to_return(status: 400, body: meta_ads_error(190))

      get url, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(message).to eq(CrmMetaConnection.error_text(:ads_login_refused))
      expect(channel.reload.reauthorization_required?).to be(true)
    end

    it 'says that the permission is missing' do
      stub_request(:get, graph_accounts).with(query: hash_including({})).to_return(status: 403, body: meta_ads_error(200))

      get url, headers: admin.create_new_auth_token, as: :json

      expect(message).to eq(CrmMetaConnection.error_text(:ads_login_permission_missing))
      expect(channel.reload.reauthorization_required?).to be(false)
    end
  end

  context 'with a token saved' do
    before { create(:crm_meta_connection, :configured, account: account, ads_permission: 'ok') }

    it 'lists what the token can read, without the token' do
      stub_accounts('1', '2')

      get url, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['ad_accounts'].pluck('external_id')).to eq(%w[1 2])
      expect(response.body).not_to include('EAAtesttoken123')
    end

    it 'saves the chosen ones with the details from Meta and starts reading them' do
      stub_accounts('1', '2')

      expect { choose('2') }.to have_enqueued_job(Crm::AdSpend::SyncJob).exactly(:once)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['ads']['accounts']).to contain_exactly(include('external_id' => '2', 'name' => 'Conta 2', 'currency' => 'BRL',
                                                                                 'status' => 'pending', 'last_synced_at' => nil))
      expect(CrmAdAccount.sole).to have_attributes(account_id: account.id, time_zone: 'America/Sao_Paulo', enabled: true)
    end

    it 'refuses an ad account the token does not see and saves nothing' do
      stub_accounts('1')

      choose('1', '99')

      expect(response).to have_http_status(:unprocessable_entity)
      expect(message).to include('99')
      expect(CrmAdAccount.count).to eq(0)
    end

    it 'does not take a missing list as an empty one' do
      ad_account = create(:crm_ad_account, account: account)

      [{}, { ids: nil }, { ids: '1' }].each do |params|
        patch url, params: params, headers: admin.create_new_auth_token, as: :json
        expect(response).to have_http_status(:unprocessable_entity)
      end
      expect(ad_account.reload.enabled).to be(true)

      choose
      expect(response).to have_http_status(:ok)
      expect(ad_account.reload.enabled).to be(false)
    end

    it 'stops reading the ones left out, keeps their numbers and does not need Meta for it' do
      spend = create(:crm_ad_spend, ad_account: create(:crm_ad_account, account: account, external_id: '1'))

      expect { choose }.not_to have_enqueued_job(Crm::AdSpend::SyncJob)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['ads']['accounts']).to eq([])
      expect(spend.reload.ad_account).not_to be_enabled
      expect(a_request(:any, /graph\.facebook\.com/)).not_to have_been_made
    end

    it 'does not touch the choice of another account' do
      other = create(:crm_ad_account, external_id: '1')

      choose

      expect(other.reload).to be_enabled
    end

    it 'says what is wrong in plain words' do
      { 190 => :token_refused, 200 => :ads_read_missing, 17 => :ads_limit, 2 => :meta_unreachable }.each do |code, key|
        stub_request(:get, graph_accounts).with(query: hash_including({})).to_return(status: 400, body: meta_ads_error(code))
        get url, headers: admin.create_new_auth_token, as: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(message).to eq(I18n.t("meta_capi.errors.#{key}"))
      end
    end

    it 'is only for administrators of the account' do
      get url, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
      choose('1', user: agent)
      expect(response).to have_http_status(:unauthorized)
      choose('1', user: create(:user, account: create(:account), role: :administrator))
      expect(response).to have_http_status(:unauthorized)
      expect(a_request(:any, /graph\.facebook\.com/)).not_to have_been_made
    end

    it 'is refused with the Ads module off, and the Meta page says so' do
      account.disable_features!('crm_ads')

      get url, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:forbidden)

      get connection_url, headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body['ads']).to be_nil
    end
  end

  it 'asks for the token first' do
    get url, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    choose('1')
    expect(message).to eq(I18n.t('meta_capi.errors.token_required'))
  end

  describe 'checking the token' do
    before { create(:crm_ad_account, account: account) }

    def save_token(*granted)
      stub_request(:get, "#{MetaAdsHelpers::GRAPH}/me/permissions")
        .to_return(body: { data: granted.map { |name| { permission: name, status: 'granted' } } }.to_json)
      patch connection_url, params: { meta_connection: { token: 'EAAnew' } }, headers: admin.create_new_auth_token, as: :json
    end

    it 'records ads_read apart from the Conversions API permissions and resumes the reading, with the CAPI module off' do
      expect { save_token('ads_read') }.to have_enqueued_job(Crm::AdSpend::SyncJob).exactly(:once)

      expect(response.parsed_body).to include('module_enabled' => false, 'token_status' => 'missing_permission', 'ready' => false)
      expect(response.parsed_body['ads']).to include('permission' => 'ok', 'required_permission' => 'ads_read')
    end

    it 'keeps the Conversions API fine without ads_read and reads nothing' do
      expect { save_token('whatsapp_business_management', 'whatsapp_business_manage_events') }.not_to have_enqueued_job(Crm::AdSpend::SyncJob)

      expect(response.parsed_body).to include('token_status' => 'ok')
      expect(response.parsed_body['ads']).to include('permission' => 'missing')
    end
  end
end
