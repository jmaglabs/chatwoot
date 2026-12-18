require 'rails_helper'

RSpec.describe 'Super Admin Account Users API', type: :request do
  let(:super_admin) { create(:super_admin) }

  describe 'GET /super_admin/account_users/new' do
    context 'when it is an unauthenticated super admin' do
      it 'returns unauthorized' do
        get '/super_admin/account_users/new'
        expect(response).to have_http_status(:redirect)
      end
    end

    context 'when it is an authenticated super admin' do
      it 'shows the account user create page' do
        sign_in(super_admin, scope: :super_admin)
        get '/super_admin/account_users/new'
        expect(response).to have_http_status(:success)
      end

      it 'renders remote association selectors in the Super Admin field layout' do
        create(:account, name: 'Remote account')
        create(:user, name: 'Remote user')
        sign_in(super_admin, scope: :super_admin)

        get '/super_admin/account_users/new'

        document = Nokogiri::HTML(response.body)
        selectors = document.css('[data-field] select.js-belongs-to-search-field')
        expect(selectors.map { |select| select['name'] }).to eq(%w[account_user[account_id] account_user[user_id]])
        expect(selectors.map { |select| URI(select['data-url']).path }).to eq(%w[/super_admin/accounts.json /super_admin/users.json])
        expect(selectors.css('option').map { |option| option['value'] }.reject(&:blank?)).to be_empty
      end

      it 'returns remote account and user search results for the association selectors' do
        account = create(:account, name: 'Remote lookup account')
        user = create(:user, name: 'Remote lookup user')
        sign_in(super_admin, scope: :super_admin)

        get '/super_admin/accounts.json', params: { search: account.name }
        expect(response).to have_http_status(:success)
        expect(response.parsed_body['resources']).to eq([{ 'id' => account.id, 'dashboard_display_name' => "##{account.id} #{account.name}" }])

        get '/super_admin/users.json', params: { search: user.email }
        expect(response).to have_http_status(:success)
        expect(response.parsed_body['resources']).to eq(
          [{ 'id' => user.id, 'dashboard_display_name' => "##{user.id} #{user.name}", 'email' => user.email }]
        )
      end
    end
  end

  describe 'POST /super_admin/account_users' do
    let(:account) { create(:account, name: 'Nova <i>conta</i>') }
    let(:user) { create(:user, name: 'Ana <b>teste</b>') }
    let(:account_page) { "/super_admin/accounts/#{account.id}" }

    def link_user(params, from: account_page)
      post '/super_admin/account_users', params: { account_user: params }, headers: { 'HTTP_REFERER' => from }
    end

    def form_error
      follow_redirect!
      Nokogiri::HTML(response.body).at_css('[data-form-error]')&.text.to_s.squish
    end

    it 'links nobody without a super admin session' do
      link_user({ account_id: account.id, user_id: user.id, role: 'agent' })

      expect(response).to redirect_to('/super_admin/sign_in')
      expect(account.account_users.count).to eq(0)
    end

    context 'when it is an authenticated super admin' do
      before { sign_in(super_admin, scope: :super_admin) }

      it 'links an existing user with the chosen role and escapes the names in the notice' do
        link_user({ account_id: account.id, user_id: user.id, role: 'administrator' })

        expect(response).to redirect_to(account_page)
        expect(account.account_users.sole).to have_attributes(user_id: user.id, role: 'administrator')
        expect(flash[:notice]).to eq('Ana &lt;b&gt;teste&lt;/b&gt; is now part of the Nova &lt;i&gt;conta&lt;/i&gt; account.')
      end

      it 'links someone removed a moment ago, whose notification setting is still there' do
        create(:account_user, account: account, user: user).destroy!
        link_user({ account_id: account.id, user_id: user.id, role: 'agent' })

        expect(form_error).to eq('')
        expect(account.account_users.count).to eq(1)
        expect(user.notification_settings.where(account: account).count).to eq(1)
      end

      it 'says next to the form that the user is already in the account' do
        create(:account_user, account: account, user: user, role: :agent)
        link_user({ account_id: account.id, user_id: user.id, role: 'administrator' })

        expect(form_error).to eq('Ana <b>teste</b> is already part of the Nova <i>conta</i> account.')
        expect(account.account_users.sole.role).to eq('agent')
      end

      it 'asks for a user when none was chosen and keeps the chosen role' do
        link_user({ account_id: account.id, user_id: '', role: 'administrator' })

        expect(flash[:notice]).to be_nil
        expect(form_error).to eq('Pick a person from the list before linking.')
        selected = Nokogiri::HTML(response.body).at_css('select[name="account_user[role]"] option[selected]')
        expect(selected['value']).to eq('administrator')
      end

      it 'refuses an unknown role' do
        link_user({ account_id: account.id, user_id: user.id, role: 'owner' })

        expect(form_error).to eq('Pick a role: Agent or Administrator.')
        expect(account.account_users.count).to eq(0)
      end

      it 'links and shows errors on the user page too' do
        user_page = "/super_admin/users/#{user.id}"
        link_user({ account_id: '', user_id: user.id, role: 'agent' }, from: user_page)
        expect(form_error).to eq('Pick an account from the list before linking.')

        link_user({ account_id: account.id, user_id: user.id, role: 'agent' }, from: user_page)
        expect(response).to redirect_to(user_page)
        expect(user.accounts).to contain_exactly(account)
      end

      it 'shows the error on the standalone form' do
        link_user({ account_id: account.id, user_id: '', role: 'agent' }, from: '/super_admin/account_users/new')

        follow_redirect!
        expect(response.body).to include('Pick a person from the list before linking.')
      end
    end
  end
end
