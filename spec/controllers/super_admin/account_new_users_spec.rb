require 'rails_helper'

RSpec.describe 'Super Admin new user of an account', type: :request do
  let(:super_admin) { create(:super_admin) }
  let!(:account) { create(:account) }
  let(:typed) { { name: 'Dora <b>teste</b>', email: ' Dora@Example.com ', password: 'Password1!', role: 'administrator' } }
  let(:page) { Nokogiri::HTML(response.body) }
  let(:form_error) { page.at_css('[data-form-error]') }

  def create_user(params)
    post "/super_admin/accounts/#{account.id}/create_user", params: { new_user: params },
                                                            headers: { 'HTTP_REFERER' => "/super_admin/accounts/#{account.id}" }
  end

  it 'creates nobody without a super admin session' do
    expect { create_user(typed) }.not_to change(User, :count)
    expect(response).to redirect_to('/super_admin/sign_in')
  end

  context 'when it is an authenticated super admin' do
    before { sign_in(super_admin, scope: :super_admin) }

    it 'offers to create a person or link an existing one when the account is empty' do
      get "/super_admin/accounts/#{account.id}"

      titles = page.css('#panel-users').text.squish
      expect(titles).to include('No users in this account yet', 'Create a new user', 'Link an existing user')
    end

    it 'creates a confirmed person linked to the account, without sending an email' do
      expect { create_user(typed) }.to change(User, :count).by(1).and(not_change { ActionMailer::Base.deliveries.count })

      user = User.from_email('dora@example.com')
      expect(user).to be_confirmed
      expect(user.valid_password?('Password1!')).to be(true)
      expect(account.account_users.sole).to have_attributes(user_id: user.id, role: 'administrator')
      expect(response).to redirect_to("/super_admin/accounts/#{account.id}")
      expect(flash[:notice]).to include('Dora &lt;b&gt;teste&lt;/b&gt;', 'dora@example.com')
      expect(flash[:notice]).not_to include('Password1!')
    end

    it 'never creates a super admin' do
      expect { create_user(typed.merge(type: 'SuperAdmin')) }.not_to change(SuperAdmin, :count)
      expect(User.from_email('dora@example.com').type).to be_nil
    end

    it 'does not touch a person who already exists and offers to link them' do
      existing = create(:user, name: 'Ana', email: 'dora@example.com', password: 'Original1!')

      expect { create_user(typed) }.not_to change(User, :count)

      expect(existing.reload.name).to eq('Ana')
      expect(existing.valid_password?('Original1!')).to be(true)
      expect(account.account_users.count).to eq(0)

      follow_redirect!
      expect(form_error.text).to include('Ana already', 'dora@example.com')
      fields = form_error.css('input[name^="account_user"]').to_h { |input| [input['name'], input['value']] }
      expect(fields).to eq(
        'account_user[account_id]' => account.id.to_s, 'account_user[user_id]' => existing.id.to_s, 'account_user[role]' => 'administrator'
      )
    end

    it 'does not offer the link when the person is already in the account' do
      create(:user, email: 'dora@example.com', account: account)
      create_user(typed)

      follow_redirect!
      expect(form_error.text).to include('already')
      expect(form_error.css('form')).to be_empty
    end

    [ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique].each do |error|
      it "offers the link when the same email is created at the same moment (#{error.name.demodulize})" do
        existing = create(:user, name: 'Ana', email: 'dora@example.com')
        allow(User).to receive(:from_email).and_return(nil, existing)
        new_user = User.new
        allow(new_user).to receive_messages(valid?: true)
        allow(new_user).to receive(:save!).and_raise(error)
        allow(User).to receive(:new).and_return(new_user)

        expect { create_user(typed) }.not_to change(AccountUser, :count)
        expect(response).to have_http_status(:found)

        follow_redirect!
        expect(form_error.text).to include('Ana already', 'dora@example.com')
      end
    end

    it 'explains a weak password and keeps what was typed, except the password' do
      expect { create_user(typed.merge(password: 'weakpass')) }.not_to change(User, :count)

      follow_redirect!
      expect(form_error.text.squish).to start_with('This password does not work')
      expect(page.at_css('#new_user_name')['value']).to eq('Dora <b>teste</b>')
      expect(page.at_css('#new_user_email')['value']).to eq('dora@example.com')
      expect(page.at_css('#new_user_role option[selected]')['value']).to eq('administrator')
      expect(page.at_css('#new_user_password')['value']).to be_nil
      expect(response.body).not_to include('weakpass')
    end

    it 'lists every field that needs a fix' do
      create_user(name: ' ', email: 'not-an-email', password: '', role: 'owner')

      follow_redirect!
      expect(form_error.css('li').size).to eq(4)
      expect(User.where(email: 'not-an-email')).to be_empty
    end

    it 'shows the messages of one account only on its page' do
      other_account = create(:account)
      create_user(typed.merge(password: 'weakpass'))

      get "/super_admin/accounts/#{other_account.id}"
      expect(form_error).to be_nil
    end

    it 'shows the tab in Portuguese' do
      with_modified_env(DEFAULT_LOCALE: 'pt_BR') { get "/super_admin/accounts/#{account.id}" }

      tab = page.at_css('#panel-users')
      expect(tab.text.squish).to include('Nenhum usuário nesta conta ainda', 'Criar usuário novo', 'Vincular usuário existente', 'Papel')
      expect(tab.css('select[name="new_user[role]"] option').map(&:text)).to eq(%w[Agente Administrador])
      expect(page.text).to include('Ativa', account.created_at.strftime('%d/%m/%Y'))
    end
  end
end
