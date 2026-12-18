require 'rails_helper'

RSpec.describe 'CRM Google Ads connection', :google_ads, type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:url) { "/api/v1/accounts/#{account.id}/crm/google_connection" }
  let(:ads_url) { "#{url}/ad_accounts" }

  before { google_app }

  def call(method, path = url, user: admin, **params)
    public_send(method, path, params: params, headers: user.create_new_auth_token, as: :json)
  end

  def message
    response.parsed_body['message']
  end

  # Opens the Google page: the state it got.
  def ask
    call(:post, "#{url}/authorization")
    Rack::Utils.parse_query(URI.parse(response.parsed_body['url']).query)
  end

  def google_answers(scope: Crm::AdSpend::GoogleLogin::SCOPE, refresh_token: 'fake-refresh-token')
    stub_request(:post, /oauth2|accounts\.google/).to_return(
      body: { access_token: 'fake-access-token', refresh_token: refresh_token, scope: scope, token_type: 'Bearer' }.to_json,
      headers: { 'Content-Type' => 'application/json' }
    )
  end

  def come_back(state, code: 'fake-code', **)
    get '/google_ads/callback', params: { state: state, code: code, ** }.compact
  end

  def back_with(result)
    redirect_to("/app/accounts/#{account.id}/settings/google-ads?result=#{result}")
  end

  it 'starts empty and calls nobody' do
    call(:get)

    expect(response.parsed_body).to include('configured' => true, 'connected' => false, 'token_status' => 'missing', 'ads' => { 'accounts' => [] })
    expect(CrmGoogleConnection.count).to eq(0)
    expect(a_request(:any, /google/)).not_to have_been_made
  end

  it 'is only for administrators, with the Ads module on' do
    outsider = create(:user, account: create(:account), role: :administrator)
    [[:get, url], [:delete, url], [:post, "#{url}/authorization"], [:get, ads_url], [:patch, ads_url]].each do |method, path|
      [agent, outsider].each do |user|
        call(method, path, user: user)
        expect(response).to have_http_status(:unauthorized)
      end
    end

    account.disable_features!('crm_ads')
    call(:get)
    expect(response).to have_http_status(:forbidden)
  end

  it 'says when the installation has no Google app' do
    google_app(id: nil)
    call(:post, "#{url}/authorization")

    expect(response).to have_http_status(:unprocessable_entity)
    expect(message).to eq(I18n.t('google_ads.errors.not_configured'))
  end

  describe 'connecting' do
    it 'asks only for the ads permission and saves the login that comes back' do
      google_answers
      ad_account = create(:crm_ad_account, account: account, platform: 'google')
      create(:crm_ad_account, account: account)

      asked = ask
      expect(asked).to include('scope' => 'https://www.googleapis.com/auth/adwords', 'access_type' => 'offline', 'prompt' => 'consent',
                               'redirect_uri' => Crm::AdSpend::GoogleLogin.callback_url, 'client_id' => 'fake-client-id')

      expect { come_back(asked['state']) }.to have_enqueued_job(Crm::AdSpend::SyncJob).with(ad_account.id).exactly(:once)
      expect(response).to back_with('connected')
      expect(CrmGoogleConnection.sole).to have_attributes(account_id: account.id, refresh_token: 'fake-refresh-token', token_status: 'ok',
                                                          connected_by: admin)

      call(:get)
      expect(response.parsed_body).to include('connected' => true, 'connected_by' => admin.name)
      expect(response.body).not_to match(/fake-(refresh|access|client-secret)/)
    end

    it 'does not save a login without the permission or without a lasting token' do
      google_answers(scope: 'openid')
      come_back(ask['state'])
      expect(response).to back_with('incomplete')

      google_answers(refresh_token: nil)
      come_back(ask['state'])
      expect(response).to back_with('incomplete')

      stub_request(:post, /oauth2|accounts\.google/).to_return(status: 400, body: '{"error":"invalid_grant"}')
      come_back(ask['state'])
      expect(response).to back_with('failed')

      come_back(ask['state'], code: nil, error: 'access_denied')
      expect(response).to back_with('denied')
      expect(CrmGoogleConnection.count).to eq(0)
    end

    it 'refuses an answer that is made up, late, repeated or from another browser' do
      google_answers
      come_back('made-up')
      expect(response).to redirect_to('/')

      state = ask['state']
      travel 16.minutes
      come_back(state)
      expect(response).to redirect_to('/')

      state = ask['state']
      cookies.delete('google_ads_login')
      come_back(state)
      expect(response).to redirect_to('/')

      state = ask['state']
      come_back(state)
      CrmGoogleConnection.sole.disconnect!
      come_back(state)
      expect(response).to redirect_to('/')
      expect(CrmGoogleConnection.sole.token_configured?).to be(false)
    end

    it 'checks the person and the module again when Google comes back' do
      google_answers
      state = ask['state']
      account.account_users.find_by(user: admin).update!(role: :agent)
      come_back(state)
      expect(response).to back_with('not_allowed')

      account.account_users.find_by(user: admin).update!(role: :administrator)
      state = ask['state']
      account.disable_features!('crm_ads')
      come_back(state)
      expect(response).to back_with('not_allowed')
      expect(CrmGoogleConnection.count).to eq(0)
    end
  end

  describe 'connected' do
    let!(:connection) { create(:crm_google_connection, :connected, account: account, connected_by: admin) }

    before { stub_google_token }

    it 'forgets the login, keeps the numbers and does not call Google' do
      spend = create(:crm_ad_spend, ad_account: create(:crm_ad_account, account: account, platform: 'google'))

      call(:delete)

      expect(response.parsed_body).to include('connected' => false, 'token_status' => 'missing')
      expect(connection.reload.refresh_token).to be_nil
      expect(spend.reload).to be_present
      expect(a_request(:any, /google/)).not_to have_been_made
    end

    it 'lists and saves the ad accounts, apart from the ones of Meta' do
      meta = create(:crm_ad_account, account: account, external_id: '111')
      stub_google_logins('111' => {}, '222' => {})

      call(:get, ads_url)
      expect(response.parsed_body['ad_accounts'].pluck('external_id')).to eq(%w[111 222])

      expect { call(:patch, ads_url, ids: ['222']) }.to have_enqueued_job(Crm::AdSpend::SyncJob).exactly(:once)
      expect(response.parsed_body['ads']['accounts']).to contain_exactly(include('external_id' => '222', 'status' => 'pending'))

      call(:patch, ads_url, ids: ['333'])
      expect(message).to include('333')
      call(:patch, ads_url)
      expect(message).to eq(I18n.t('google_ads.errors.ad_accounts_required'))
      expect(meta.reload).to be_enabled
    end

    it 'says what is wrong in plain words and remembers a refused login' do
      list = stub_request(:get, "#{GoogleAdsHelpers::ADS}/customers:listAccessibleCustomers")
      { 'DEVELOPER_TOKEN_NOT_APPROVED' => :project_not_approved, 'NOT_ADS_USER' => :token_refused }.each do |code, key|
        list.to_return(status: 403, body: google_error(code).to_json)
        call(:get, ads_url)
        expect(response).to have_http_status(:unprocessable_entity)
        expect(message).to eq(I18n.t("google_ads.errors.#{key}"))
      end
      expect(connection.reload.token_status).to eq('invalid')

      list.to_return(status: 429, body: '{}')
      call(:get, ads_url)
      expect(message).to eq(I18n.t('google_ads.errors.limit'))
      list.to_timeout
      call(:get, ads_url)
      expect(message).to eq(I18n.t('google_ads.errors.unreachable'))
    end
  end

  it 'asks to connect before choosing ad accounts' do
    call(:get, ads_url)
    expect(message).to eq(I18n.t('google_ads.errors.token_required'))
  end
end
