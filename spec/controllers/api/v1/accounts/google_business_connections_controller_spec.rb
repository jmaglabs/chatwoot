require 'rails_helper'

RSpec.describe 'Google Business connection', :google_ads, :google_business, type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:url) { "/api/v1/accounts/#{account.id}/google_business_connection" }
  let(:profiles_url) { "#{url}/profiles" }

  before { google_app }

  def call(method, path = url, user: admin, **params)
    public_send(method, path, params: params, headers: user.create_new_auth_token, as: :json)
  end

  def message
    response.parsed_body['message']
  end

  def text(key, **)
    I18n.t("google_business.errors.#{key}", **)
  end

  # Opens the Google page: what it got.
  def ask
    call(:post, "#{url}/authorization")
    Rack::Utils.parse_query(URI.parse(response.parsed_body['url']).query)
  end

  def google_answers(scope: GoogleBusiness::Login::SCOPE, refresh_token: 'fake-refresh-token')
    stub_request(:post, /oauth2|accounts\.google/).to_return(
      body: { access_token: 'fake-access-token', refresh_token: refresh_token, scope: scope, token_type: 'Bearer' }.to_json,
      headers: { 'Content-Type' => 'application/json' }
    )
  end

  def come_back(state, code: 'fake-code', **)
    get '/google_business/callback', params: { state: state, code: code, ** }.compact
  end

  def back_with(result)
    redirect_to("/app/accounts/#{account.id}/settings/google-business?result=#{result}")
  end

  it 'starts empty and calls nobody' do
    call(:get)

    expect(response.parsed_body).to include('configured' => true, 'connected' => false, 'token_status' => 'missing', 'profiles' => [])
    expect(GoogleBusinessConnection.count).to eq(0)
    expect(a_request(:any, /google/)).not_to have_been_made
  end

  it 'is only for administrators of the account' do
    outsider = create(:user, account: create(:account), role: :administrator)
    [[:get, url], [:delete, url], [:post, "#{url}/authorization"], [:get, profiles_url], [:patch, profiles_url]].each do |method, path|
      [agent, outsider].each do |user|
        call(method, path, user: user)
        expect(response).to have_http_status(:unauthorized)
      end
    end
  end

  it 'says when the installation has no Google app' do
    google_app(id: nil)
    call(:post, "#{url}/authorization")

    expect(response).to have_http_status(:unprocessable_entity)
    expect(message).to eq(text(:not_configured))
  end

  describe 'connecting' do
    it 'asks only for the business permission and saves the login that comes back' do
      google_answers
      asked = ask
      expect(asked).to include('scope' => 'https://www.googleapis.com/auth/business.manage', 'access_type' => 'offline', 'prompt' => 'consent',
                               'redirect_uri' => GoogleBusiness::Login.callback_url, 'client_id' => 'fake-client-id')

      come_back(asked['state'])
      expect(response).to back_with('connected')
      expect(GoogleBusinessConnection.sole).to have_attributes(account_id: account.id, refresh_token: 'fake-refresh-token', token_status: 'ok',
                                                               connected_by: admin)

      call(:get)
      expect(response.parsed_body).to include('connected' => true, 'connected_by' => admin.name)
      expect(response.body).not_to match(/fake-(refresh|access|client-secret)/)
    end

    it 'connects again after a refusal and keeps the chosen profiles that the login reaches' do
      connection = create(:google_business_connection, :connected, account: account, token_status: 'invalid', token_error: 'x')
      profile = create(:google_business_profile, google_business_connection: connection, location_name: 'locations/10')
      google_answers(refresh_token: 'fake-refresh-token-2')
      stub_google_business('accounts/1' => [google_location('10')])

      come_back(ask['state'])

      expect(connection.reload).to have_attributes(refresh_token: 'fake-refresh-token-2', token_status: 'ok', token_error: nil)
      expect(connection.profiles).to eq([profile])
      expect(profile.reload.lost_at).to be_nil
      expect(GoogleBusiness::SyncReviewsJob).to have_been_enqueued.with(connection.id)
    end

    it 'does not keep using, in silence, the profiles that another Google account does not reach' do
      connection = create(:google_business_connection, :connected, account: account)
      create(:google_business_profile, google_business_connection: connection, location_name: 'locations/10')
      google_answers
      stub_google_business('accounts/7' => [google_location('99')])

      come_back(ask['state'])
      call(:get)

      expect(response.parsed_body['profiles_to_check']).to be(false)
      expect(response.parsed_body['profiles'].sole).to include('location_name' => 'locations/10', 'lost' => true)
    end

    it 'connects, and says that the profiles were not checked, when Google does not list them' do
      connection = create(:google_business_connection, :connected, account: account)
      create(:google_business_profile, google_business_connection: connection)
      google_answers
      stub_request(:get, GoogleBusinessHelpers::ACCOUNTS).with(query: hash_including({})).to_return(status: 500)

      come_back(ask['state'])
      expect(response).to back_with('connected')

      call(:get)
      expect(response.parsed_body).to include('connected' => true, 'profiles_to_check' => true)
    end

    it 'tells apart an empty permission box, a missing lasting token, a failure and a refusal' do
      google_answers(scope: 'openid')
      come_back(ask['state'])
      expect(response).to back_with('permission_missing')

      google_answers(refresh_token: nil)
      come_back(ask['state'])
      expect(response).to back_with('incomplete')

      stub_request(:post, /oauth2|accounts\.google/).to_return(status: 400, body: '{"error":"invalid_grant"}')
      come_back(ask['state'])
      expect(response).to back_with('failed')

      come_back(ask['state'], code: nil, error: 'access_denied')
      expect(response).to back_with('denied')
      expect(GoogleBusinessConnection.count).to eq(0)
    end

    it 'refuses an answer that is made up, late, repeated, from another login or from another browser' do
      google_answers
      come_back('made-up')
      expect(response).to redirect_to('/')

      state = ask['state']
      travel 16.minutes
      come_back(state)
      expect(response).to redirect_to('/')

      state = ask['state']
      cookies.delete('google_business_login')
      come_back(state)
      expect(response).to redirect_to('/')

      ask
      come_back(Rack::Utils.parse_query(URI.parse(Crm::AdSpend::GoogleLogin.new.url(account: account, user: admin, nonce: 'x')).query)['state'])
      expect(response).to redirect_to('/')

      state = ask['state']
      come_back(state)
      GoogleBusinessConnection.sole.disconnect!
      come_back(state)
      expect(response).to redirect_to('/')
      expect(GoogleBusinessConnection.sole.token_configured?).to be(false)
    end

    it 'checks the person and the account again when Google comes back' do
      google_answers
      state = ask['state']
      account.account_users.find_by(user: admin).update!(role: :agent)
      come_back(state)
      expect(response).to back_with('not_allowed')

      account.account_users.find_by(user: admin).update!(role: :administrator)
      state = ask['state']
      account.update!(status: :suspended)
      come_back(state)
      expect(response).to back_with('not_allowed')
      expect(GoogleBusinessConnection.count).to eq(0)
    end
  end

  describe 'connected' do
    let!(:connection) { create(:google_business_connection, :connected, account: account, connected_by: admin) }

    before { stub_google_token }

    it 'forgets the login, frees the profiles and does not call Google' do
      profile = create(:google_business_profile, google_business_connection: connection)

      call(:delete)

      expect(response.parsed_body).to include('connected' => false, 'token_status' => 'missing', 'profiles' => [])
      expect(connection.reload.refresh_token).to be_nil
      expect(a_request(:any, /google/)).not_to have_been_made

      other = create(:google_business_connection, :connected)
      expect(create(:google_business_profile, google_business_connection: other, location_name: profile.location_name)).to be_persisted
    end

    it 'lists the profiles and saves the chosen ones' do
      stub_google_business('accounts/1' => [google_location('10', title: 'Padaria'), google_location('11', title: 'Açougue')])

      call(:get, profiles_url)
      expect(response.parsed_body['profiles'].pluck('title')).to eq(%w[Açougue Padaria])

      call(:patch, profiles_url, location_names: ['locations/10'])
      expect(response.parsed_body['profiles']).to eq([{ 'id' => connection.profiles.sole.id, 'location_name' => 'locations/10', 'title' => 'Padaria',
                                                        'address' => nil, 'lost' => false, 'reviews_error' => nil, 'ai_mode' => 'off',
                                                        'ai_instructions' => nil }])
      expect(GoogleBusiness::SyncReviewsJob).to have_been_enqueued.with(connection.id)

      [{}, { location_names: [nil] }, { location_names: [''] }, { location_names: ['locations/10', { x: 1 }] }].each do |wrong|
        call(:patch, profiles_url, **wrong)
        expect(response).to have_http_status(:unprocessable_entity)
        expect(message).to eq(text(:profiles_required))
      end
      expect(connection.profiles.pluck(:location_name)).to eq(['locations/10'])

      call(:patch, profiles_url, location_names: [])
      expect(response.parsed_body['profiles']).to eq([])
    end

    it 'asks to connect again, now and later, when Google refuses the login' do
      stub_google_token(status: 400, body: { error: 'invalid_grant' })

      call(:get, profiles_url)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(message).to eq(text(:token_refused))
      expect(connection.reload).to have_attributes(token_status: 'invalid', token_error: text(:token_refused))
    end

    it 'does not blame the login for what the Google project still needs' do
      stub_request(:get, GoogleBusinessHelpers::ACCOUNTS).with(query: hash_including({})).to_return(status: 429, body: '{}')

      call(:get, profiles_url)

      expect(message).to eq(text(:limit))
      expect(connection.reload.token_status).to eq('ok')
    end
  end

  it 'asks to connect before choosing profiles' do
    [[:get, {}], [:patch, { location_names: [] }]].each do |method, params|
      call(method, profiles_url, **params)
      expect(message).to eq(text(:token_required))
    end
  end
end
