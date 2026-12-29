require 'rails_helper'

RSpec.describe 'Google Business connection', :google_ads, :google_business, type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:url) { "/api/v1/accounts/#{account.id}/google_business_connections" }

  before do
    google_app
    stub_google_business
  end

  def call(method, path = url, user: admin, **params)
    public_send(method, path, params: params, headers: user.create_new_auth_token, as: :json)
  end

  def message
    response.parsed_body['message']
  end

  def text(key, **)
    I18n.t("google_business.errors.#{key}", **)
  end

  def available_url(connection)
    "#{url}/#{connection.id}/available_profiles"
  end

  def profile_url(profile)
    "/api/v1/accounts/#{account.id}/google_business_profiles/#{profile.id}"
  end

  def connections
    response.parsed_body['connections']
  end

  # Opens the Google page: what it got.
  def ask(**)
    call(:post, "#{url}/authorization", **)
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

  # login: the one the page chooses the profiles of.
  def back_with(result, login: nil, profile: nil)
    redirect_to("/app/accounts/#{account.id}/settings/google-business#{"/#{profile.id}" if profile}?" \
                "#{{ login: login&.id, result: result }.compact.to_query}")
  end

  it 'starts empty and calls nobody' do
    call(:get)

    expect(response.parsed_body).to include('configured' => true, 'connections' => [])
    expect(a_request(:any, /google/)).not_to have_been_made
  end

  it 'is only for administrators of the account' do
    profile = create(:google_business_profile, google_business_connection: create(:google_business_connection, :connected, account: account))
    connection = profile.google_business_connection
    outsider = create(:user, account: create(:account), role: :administrator)
    [[:get, url], [:delete, "#{url}/#{connection.id}"], [:post, "#{url}/authorization"], [:get, available_url(connection)],
     [:post, available_url(connection)], [:patch, profile_url(profile)], [:delete, profile_url(profile)]].each do |method, path|
      [agent, outsider].each do |user|
        call(method, path, user: user)
        expect(response).to have_http_status(:unauthorized)
      end
    end
  end

  it 'never reaches the login or the profile of another account' do
    foreign = create(:google_business_profile)
    login = foreign.google_business_connection
    [[:delete, "#{url}/#{login.id}"], [:get, available_url(login)], [:post, available_url(login)], [:patch, profile_url(foreign)],
     [:delete, profile_url(foreign)]].each do |method, path|
      call(method, path, ai_mode: 'auto')
      expect(response).to have_http_status(:not_found)
    end
    call(:post, "#{url}/authorization", connection_id: login.id)
    expect(response).to have_http_status(:not_found)
    expect(foreign.reload.ai_mode).to eq('off')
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
      expect(response).to back_with('connected', login: GoogleBusinessConnection.sole)
      expect(GoogleBusinessConnection.sole).to have_attributes(account_id: account.id, refresh_token: 'fake-refresh-token', token_status: 'ok',
                                                               connected_by: admin)

      call(:get)
      expect(connections.sole).to include('token_status' => 'ok', 'connected_by' => admin.name, 'profiles' => [])
      expect(response.body).not_to match(/fake-(refresh|access|client-secret)/)
    end

    it 'adds a second Google account and leaves the first one, its profile and its settings as they are' do
      first = create(:google_business_connection, :connected, account: account)
      create(:google_business_profile, google_business_connection: first, ai_mode: 'suggest')
      before = [first.reload.attributes, first.profiles.sole.attributes]
      google_answers(refresh_token: 'fake-refresh-token-2')
      stub_google_business({ 'accounts/1' => [] }, owner: 'accounts/2')

      come_back(ask['state'])

      second = GoogleBusinessConnection.last
      expect(response).to back_with('connected', login: second)
      expect(second).to have_attributes(refresh_token: 'fake-refresh-token-2', google_account_title: 'Pessoa accounts/2')
      expect([first.reload.attributes, first.profiles.sole.attributes]).to eq(before)
    end

    it 'uses again the login that is there when the person enters with the same Google account' do
      connection = create(:google_business_connection, :connected, account: account, google_account_name: 'accounts/1')
      google_answers(refresh_token: 'fake-refresh-token-2')
      stub_google_business({ 'accounts/5' => [] }, owner: 'accounts/1')

      come_back(ask['state'])

      expect(response).to back_with('connected', login: connection)
      expect(GoogleBusinessConnection.sole.refresh_token).to eq('fake-refresh-token-2')
    end

    describe 'again, from a profile' do
      let!(:connection) do
        create(:google_business_connection, :connected, account: account, google_account_name: 'accounts/1',
                                                        token_status: 'invalid', token_error: 'x')
      end
      let!(:profile) { create(:google_business_profile, google_business_connection: connection, location_name: 'locations/10') }

      def return_to_profile
        google_answers(refresh_token: 'fake-refresh-token-2')
        come_back(ask(connection_id: connection.id, profile_id: profile.id)['state'])
      end

      def no_list(account_name)
        stub_request(:get, "#{GoogleBusinessHelpers::LOCATIONS}/#{account_name}/locations").with(query: hash_including({})).to_return(status: 500)
      end

      it 'renews that login and goes back to the page of the profile' do
        stub_google_business({ 'accounts/3' => [google_location('10')] }, owner: 'accounts/1')

        return_to_profile

        expect(response).to back_with('connected', login: connection, profile: profile)
        expect(connection.reload).to have_attributes(refresh_token: 'fake-refresh-token-2', token_status: 'ok', token_error: nil)
        expect(profile.reload).to have_attributes(lost_at: nil, google_account_name: 'accounts/3')
        expect(GoogleBusiness::SyncReviewsJob).to have_been_enqueued.with(connection.id)
      end

      it 'changes nothing when the person enters with another Google account' do
        stub_google_business({ 'accounts/3' => [google_location('10')] }, owner: 'accounts/2')

        return_to_profile

        expect(response).to back_with('other_account', login: connection, profile: profile)
        expect(GoogleBusinessConnection.sole).to have_attributes(refresh_token: 'fake-refresh-token', token_status: 'invalid')
        expect(profile.reload.lost_at).to be_nil
      end

      it 'does not keep using, in silence, a profile that the login does not reach any more' do
        stub_google_business({ 'accounts/7' => [google_location('99')] }, owner: 'accounts/1')

        return_to_profile
        call(:get)

        expect(connections.sole).to include('profiles_to_check' => false)
        expect(connections.sole['profiles'].sole).to include('location_name' => 'locations/10', 'lost' => true)
      end

      it 'renews the same Google account even when Google does not list its profiles' do
        stub_google_business({}, owner: 'accounts/1')
        no_list('accounts/1')

        return_to_profile

        expect(response).to back_with('connected', login: connection, profile: profile)
        expect(connection.reload).to have_attributes(refresh_token: 'fake-refresh-token-2', ready?: true)
      end

      describe 'without knowing who entered' do
        # A login from before the name of the Google account was saved.
        def forget_who_it_is
          connection.update!(google_account_name: nil, google_account_title: nil)
        end

        def expect_nothing_changed(result)
          before = [connection.reload.attributes, profile.reload.attributes]
          expect { return_to_profile }.not_to have_enqueued_job(GoogleBusiness::SyncReviewsJob)

          expect(response).to back_with(result, login: connection, profile: profile)
          expect([GoogleBusinessConnection.sole.attributes, profile.reload.attributes]).to eq(before)
        end

        it 'keeps the login that is there when Google fails or does not name the person' do
          stub_request(:get, GoogleBusinessHelpers::ACCOUNTS).with(query: hash_including({})).to_return(status: 500)
          expect_nothing_changed('unconfirmed')

          stub_google_business({ 'accounts/3' => [google_location('10')] })
          expect_nothing_changed('unconfirmed')
        end

        it 'takes the one that reaches every profile in use, and asks Google for them only once' do
          forget_who_it_is
          create(:google_business_profile, google_business_connection: connection, location_name: 'locations/11', lost_at: 1.day.ago)
          stub_google_business({ 'accounts/3' => [google_location('10'), google_location('99')] }, owner: 'accounts/2')

          return_to_profile

          expect(response).to back_with('connected', login: connection, profile: profile)
          expect(connection.reload).to have_attributes(refresh_token: 'fake-refresh-token-2', google_account_name: 'accounts/2', ready?: true)
          expect(a_request(:get, "#{GoogleBusinessHelpers::LOCATIONS}/accounts/3/locations").with(query: hash_including({})))
            .to have_been_made.once
        end

        it 'refuses the one that misses a profile' do
          forget_who_it_is
          create(:google_business_profile, google_business_connection: connection, location_name: 'locations/11')
          stub_google_business({ 'accounts/3' => [google_location('10')] }, owner: 'accounts/2')
          expect_nothing_changed('profiles_missing')

          connection.profiles.update_all(lost_at: 1.day.ago) # rubocop:disable Rails/SkipsModelValidations
          expect_nothing_changed('profiles_missing')
        end

        it 'refuses when Google does not list the profiles' do
          forget_who_it_is
          stub_google_business({}, owner: 'accounts/2')
          no_list('accounts/2')
          expect_nothing_changed('unconfirmed')
        end
      end

      it 'enters with a new login when that one was removed in the meantime' do
        google_answers
        state = ask(connection_id: connection.id)['state']
        profile.leave!
        come_back(state)

        expect(response).to back_with('connected', login: GoogleBusinessConnection.sole)
      end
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
      GoogleBusinessConnection.sole.leave!
      come_back(state)
      expect(response).to redirect_to('/')
      expect(GoogleBusinessConnection.count).to eq(0)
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

    it 'removes one profile at a time, frees it for another account and does not call Google' do
      profile = create(:google_business_profile, google_business_connection: connection)
      last = create(:google_business_profile, google_business_connection: connection)

      call(:delete, "#{url}/#{connection.id}")
      expect(message).to eq(text(:connection_in_use))

      call(:delete, profile_url(profile))
      expect(connections.sole['profiles'].pluck('id')).to eq([last.id])
      expect(connection.reload.refresh_token).to eq('fake-refresh-token')
      expect(create(:google_business_profile, location_name: profile.location_name)).to be_persisted

      call(:delete, profile_url(last))
      expect(connections).to eq([])
      expect(GoogleBusinessConnection.exists?(connection.id)).to be(false)
      expect(a_request(:any, /google/)).not_to have_been_made
    end

    it 'forgets a login that has no profile' do
      call(:delete, "#{url}/#{connection.id}")

      expect(connections).to eq([])
      expect(GoogleBusinessConnection.count).to eq(0)
    end

    it 'lists the profiles and adds the chosen ones' do
      stub_google_business('accounts/1' => [google_location('10', title: 'Padaria'), google_location('11', title: 'Açougue')])

      call(:get, available_url(connection))
      expect(response.parsed_body['profiles'].pluck('title')).to eq(%w[Açougue Padaria])

      call(:post, available_url(connection), location_names: ['locations/10'])
      expect(connections.sole['profiles']).to eq([{ 'id' => connection.profiles.sole.id, 'location_name' => 'locations/10', 'title' => 'Padaria',
                                                    'address' => nil, 'lost' => false, 'reviews_error' => nil, 'ai_mode' => 'off',
                                                    'ai_instructions' => nil }])
      expect(GoogleBusiness::SyncReviewsJob).to have_been_enqueued.with(connection.id)

      [{}, { location_names: [] }, { location_names: 'x' }, { location_names: [''] }, { location_names: ['locations/10', { x: 1 }] }].each do |wrong|
        call(:post, available_url(connection), **wrong)
        expect(response).to have_http_status(:unprocessable_entity)
        expect(message).to eq(text(:profiles_required))
      end

      call(:post, available_url(connection), location_names: ['locations/11'])
      expect(connections.sole['profiles'].pluck('title')).to eq(%w[Açougue Padaria])
    end

    it 'saves the settings of one profile only' do
      profile = create(:google_business_profile, google_business_connection: connection)
      other = create(:google_business_profile, google_business_connection: connection)

      call(:patch, profile_url(profile), ai_mode: 'suggest', ai_instructions: 'Texto fictício', location_name: 'locations/1')

      expect(profile.reload).to have_attributes(ai_mode: 'suggest', ai_instructions: 'Texto fictício', location_name: profile.location_name)
      expect(other.reload.ai_mode).to eq('off')
      call(:patch, profile_url(profile), ai_mode: 'x')
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'tells in the activity log which profile came and which one left' do
      stub_google_business('accounts/1' => [google_location('10', title: 'Padaria')])
      call(:post, available_url(connection), location_names: ['locations/10'])
      call(:delete, profile_url(connection.profiles.sole))

      rows = Audited::Audit.where(auditable_type: 'GoogleBusinessProfile').order(:id)
      expect(rows.map { |row| [row.action, row.audited_changes['record_name']] }).to eq([%w[create Padaria], %w[destroy Padaria]])
    end

    it 'asks to connect again, now and later, when Google refuses the login' do
      stub_google_token(status: 400, body: { error: 'invalid_grant' })

      call(:get, available_url(connection))

      expect(response).to have_http_status(:unprocessable_entity)
      expect(message).to eq(text(:token_refused))
      expect(connection.reload).to have_attributes(token_status: 'invalid', token_error: text(:token_refused))
    end

    it 'does not blame the login for what the Google project still needs' do
      stub_request(:get, GoogleBusinessHelpers::ACCOUNTS).with(query: hash_including({})).to_return(status: 429, body: '{}')

      call(:get, available_url(connection))

      expect(message).to eq(text(:limit))
      expect(connection.reload.token_status).to eq('ok')
    end
  end
end
