require 'rails_helper'

RSpec.describe 'Agents API', type: :request do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let!(:admin) { create(:user, custom_attributes: { test: 'test' }, account: account, role: :administrator) }
  let!(:agent) { create(:user, account: account, email: 'exists@example.com', role: :agent) }

  describe 'GET /api/v1/accounts/{account.id}/agents' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v1/accounts/#{account.id}/agents"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let!(:agent) { create(:user, account: account, role: :agent) }

      it 'returns all agents of account' do
        get "/api/v1/accounts/#{account.id}/agents",
            headers: agent.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        expect(response).to conform_schema(200)
        expect(response.parsed_body.size).to eq(account.users.count)
      end

      it 'returns custom fields on agents if present' do
        agent.update(custom_attributes: { test: 'test' })

        get "/api/v1/accounts/#{account.id}/agents",
            headers: agent.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        data = response.parsed_body
        expect(data.first['custom_attributes']['test']).to eq('test')
      end
    end
  end

  describe 'DELETE /api/v1/accounts/{account.id}/agents/:id' do
    let(:other_agent) { create(:user, account: account, role: :agent) }

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        delete "/api/v1/accounts/#{account.id}/agents/#{other_agent.id}"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'returns unauthorized for agents' do
        delete "/api/v1/accounts/#{account.id}/agents/#{other_agent.id}",
               headers: agent.create_new_auth_token,
               as: :json

        expect(response).to have_http_status(:unauthorized)
      end

      it 'deletes the agent and user object if associated with only one account' do
        expect(account.users).to include(other_agent)

        perform_enqueued_jobs(only: DeleteObjectJob) do
          delete "/api/v1/accounts/#{account.id}/agents/#{other_agent.id}",
                 headers: admin.create_new_auth_token,
                 as: :json
        end

        expect(response).to have_http_status(:success)
        expect(account.reload.users).not_to include(other_agent)
      end

      it 'deletes only the agent object when user is associated with multiple accounts' do
        other_account = create(:account)
        create(:account_user, account_id: other_account.id, user_id: other_agent.id)

        perform_enqueued_jobs(only: DeleteObjectJob) do
          delete "/api/v1/accounts/#{account.id}/agents/#{other_agent.id}",
                 headers: admin.create_new_auth_token,
                 as: :json
        end

        expect(response).to have_http_status(:success)
        expect(account.reload.users).not_to include(other_agent)
        expect(other_agent.account_users.count).to eq(1) # Should only be associated with other_account now
      end
    end
  end

  describe 'PUT /api/v1/accounts/{account.id}/agents/:id' do
    let(:other_agent) { create(:user, account: account, role: :agent) }

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        put "/api/v1/accounts/#{account.id}/agents/#{other_agent.id}"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      params = { name: 'TestUser' }

      it 'returns unauthorized for agents' do
        put "/api/v1/accounts/#{account.id}/agents/#{other_agent.id}",
            params: params,
            headers: agent.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:unauthorized)
      end

      it 'modifies an agent name' do
        put "/api/v1/accounts/#{account.id}/agents/#{other_agent.id}",
            params: params,
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        expect(response).to conform_schema(200)
        expect(other_agent.reload.name).to eq(params[:name])
      end

      it 'modifies an agents account user attributes' do
        put "/api/v1/accounts/#{account.id}/agents/#{other_agent.id}",
            params: { role: 'administrator', availability: 'busy', auto_offline: false },
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        response_data = response.parsed_body
        expect(response_data['role']).to eq('administrator')
        expect(response_data['availability_status']).to eq('busy')
        expect(response_data['auto_offline']).to be(false)
        expect(other_agent.account_users.first.role).to eq('administrator')
      end
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/agents' do
    let(:other_agent) { create(:user, account: account, role: :agent) }

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/agents"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      params = { name: 'NewUser', email: Faker::Internet.email, role: :agent }

      it 'returns unauthorized for agents' do
        post "/api/v1/accounts/#{account.id}/agents",
             params: params,
             headers: agent.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:unauthorized)
      end

      it 'creates a new agent' do
        post "/api/v1/accounts/#{account.id}/agents",
             params: params,
             headers: admin.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:success)
        expect(response).to conform_schema(200)
        expect(response.parsed_body['email']).to eq(params[:email])
        expect(account.users.last.name).to eq('NewUser')
      end

      context 'when the account email limit is exhausted' do
        before do
          allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)
          account.update!(limits: { 'emails' => 0 })
        end

        it 'does not create an agent' do
          expect do
            post "/api/v1/accounts/#{account.id}/agents", params: params, headers: admin.create_new_auth_token, as: :json
          end.not_to change(User, :count)

          expect(response).to have_http_status(:too_many_requests)
          expect(response.parsed_body['error']).to eq('The daily email limit for this account has been reached')
        end
      end
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/agents/bulk_create' do
    let(:emails) { ['test1@example.com', 'test2@example.com', 'test3@example.com'] }
    let(:bulk_create_params) { { emails: emails } }

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/agents/bulk_create", params: bulk_create_params

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when authenticated as admin' do
      it 'creates multiple agents successfully' do
        expect do
          post "/api/v1/accounts/#{account.id}/agents/bulk_create", params: bulk_create_params, headers: admin.create_new_auth_token
        end.to change(User, :count).by(3)

        expect(response).to have_http_status(:ok)
      end

      it 'ignores errors if account_user already exists' do
        params = { emails: ['exists@example.com', 'test1@example.com', 'test2@example.com'] }

        expect do
          post "/api/v1/accounts/#{account.id}/agents/bulk_create", params: params,
                                                                    headers: admin.create_new_auth_token
        end.to change(User, :count).by(2)

        expect(response).to have_http_status(:ok)
      end

      context 'when the account email limit is exhausted' do
        before do
          allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)
          account.update!(limits: { 'emails' => 0 })
        end

        it 'does not create new agents' do
          expect do
            post "/api/v1/accounts/#{account.id}/agents/bulk_create", params: bulk_create_params, headers: admin.create_new_auth_token
          end.not_to change(User, :count)

          expect(response).to have_http_status(:too_many_requests)
          expect(response.parsed_body['error']).to eq('The daily email limit for this account has been reached')
        end

        it 'adds existing users and continues processing after a rejected invitation' do
          first_existing_user = create(:user, email: 'first-existing@example.com')
          second_existing_user = create(:user, email: 'second-existing@example.com')
          params = {
            emails: [
              first_existing_user.email,
              'rejected-invitation@example.com',
              second_existing_user.email
            ]
          }

          expect do
            post "/api/v1/accounts/#{account.id}/agents/bulk_create", params: params, headers: admin.create_new_auth_token
          end.not_to change(User, :count)

          expect(response).to have_http_status(:too_many_requests)
          expect(account.reload.users).to include(first_existing_user, second_existing_user)
          expect(User.from_email('rejected-invitation@example.com')).to be_nil
          expect(account.emails_sent_today).to eq(0)
        end

        it 'keeps the onboarding step when an invitation is rejected' do
          account.update!(custom_attributes: { onboarding_step: 'completed' })

          post "/api/v1/accounts/#{account.id}/agents/bulk_create", params: bulk_create_params, headers: admin.create_new_auth_token

          expect(response).to have_http_status(:too_many_requests)
          expect(account.reload.custom_attributes['onboarding_step']).to eq('completed')
        end
      end

      context 'when the account has capacity for only part of the batch' do
        before do
          allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)
          account.update!(limits: { 'emails' => 1 })
        end

        it 'persists the successful invitation without leaking email capacity' do
          expect do
            post "/api/v1/accounts/#{account.id}/agents/bulk_create", params: bulk_create_params, headers: admin.create_new_auth_token
          end.to change(User, :count).by(1)

          expect(response).to have_http_status(:too_many_requests)
          expect(User.from_email(emails.first)).to be_present
          expect(User.from_email(emails.second)).to be_nil
          expect(User.from_email(emails.third)).to be_nil
          expect(account.emails_sent_today).to eq(1)
        end
      end
    end
  end

  describe 'custom roles and the last administrator' do
    let(:custom_role) { create(:custom_role, account: account) }
    let(:account_user) { agent.account_users.find_by(account: account) }

    def update_agent(user, **attributes)
      patch "/api/v1/accounts/#{account.id}/agents/#{user.id}", params: attributes, headers: admin.create_new_auth_token, as: :json
    end

    it 'gives a role of the account to a new and to an existing person, and takes it back' do
      post "/api/v1/accounts/#{account.id}/agents", params: { name: 'New', email: 'new@example.com', role: 'agent', custom_role_id: custom_role.id },
                                                    headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:success)
      expect(response.parsed_body['custom_role_id']).to eq(custom_role.id)

      update_agent(agent, role: 'agent', custom_role_id: custom_role.id)
      expect(account_user.reload.custom_role).to eq(custom_role)
      update_agent(agent, availability: 'busy')
      expect(account_user.reload.custom_role).to eq(custom_role)
      update_agent(agent, role: 'agent', custom_role_id: nil)
      expect(account_user.reload.custom_role).to be_nil
    end

    it 'refuses a role of another account' do
      update_agent(agent, custom_role_id: create(:custom_role).id)

      expect(response).to have_http_status(:unprocessable_content)
      expect(account_user.reload.custom_role_id).to be_nil
    end

    it 'refuses it to who is not an administrator' do
      patch "/api/v1/accounts/#{account.id}/agents/#{agent.id}", params: { custom_role_id: custom_role.id, role: 'administrator' },
                                                                 headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(account_user.reload).to have_attributes(custom_role_id: nil, role: 'agent')
    end

    it 'keeps the last administrator' do
      update_agent(admin, role: 'agent')
      expect(response).to have_http_status(:unprocessable_content)
      update_agent(admin, role: 'agent', custom_role_id: custom_role.id)
      expect(response).to have_http_status(:unprocessable_content)
      delete "/api/v1/accounts/#{account.id}/agents/#{admin.id}", headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_content)
      expect(admin.account_users.find_by(account: account).role).to eq('administrator')
    end

    it 'lets an administrator leave when there is another one' do
      create(:user, account: account, role: :administrator)
      update_agent(admin, role: 'agent')

      expect(response).to have_http_status(:success)
      expect(admin.account_users.find_by(account: account).role).to eq('agent')
    end
  end

  describe 'systems of each person (AccountSystems)' do
    let(:account_user) { agent.account_users.find_by(account: account) }

    def create_agent(**attributes)
      post "/api/v1/accounts/#{account.id}/agents", params: { role: 'agent', **attributes }, headers: admin.create_new_auth_token, as: :json
    end

    def update_agent(user, by: admin, **attributes)
      patch "/api/v1/accounts/#{account.id}/agents/#{user.id}", params: attributes, headers: by.create_new_auth_token, as: :json
    end

    it 'lists the systems of each person: an administrator has all of them' do
      account_user.update!(systems: %w[social])

      get "/api/v1/accounts/#{account.id}/agents", headers: admin.create_new_auth_token, as: :json

      expect(response).to conform_schema(200)
      expect(response.parsed_body.to_h { |item| [item['id'], item['systems']] }).to eq(admin.id => %w[chat social], agent.id => %w[social])
    end

    it 'gives every system to a new person, or the ones the administrator chose' do
      create_agent(name: 'New', email: 'new@example.com')
      expect(response.parsed_body['systems']).to eq(%w[chat social])

      create_agent(name: 'Social', email: 'social@example.com', systems: %w[social])
      expect(response).to conform_schema(200)
      expect(response.parsed_body['systems']).to eq(%w[social])
      expect(User.from_email('social@example.com').account_users.find_by(account: account).systems).to eq(%w[social])
    end

    it 'changes the systems of a person, and keeps them when the request does not bring them' do
      update_agent(agent, role: 'agent', systems: %w[chat])

      expect(response).to have_http_status(:success)
      expect(response).to conform_schema(200)
      expect(response.parsed_body['systems']).to eq(%w[chat])

      update_agent(agent, availability: 'busy')
      expect(account_user.reload).to have_attributes(systems: %w[chat], availability: 'busy')
    end

    it 'refuses a person without any system' do
      [[], %w[unknown]].each do |systems|
        update_agent(agent, systems: systems)

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body['message']).to include('Choose at least one system for this person.')
      end
      expect(account_user.reload.systems).to eq(%w[chat social])

      expect { create_agent(name: 'None', email: 'none@example.com', systems: []) }.not_to change(User, :count)
      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'keeps every system with an administrator' do
      update_agent(admin, systems: %w[social])
      expect(response.parsed_body['systems']).to eq(%w[chat social])

      update_agent(agent, role: 'administrator', systems: %w[social])
      expect(response.parsed_body['systems']).to eq(%w[chat social])
      expect(account_user.reload.systems).to eq(%w[chat social])
    end

    it 'gives the short links where the installation has an address for them' do
      with_modified_env(SHORT_LINKS_DOMAIN: 'go.example.com') do
        update_agent(agent, role: 'agent', systems: %w[chat links])
        expect(response).to conform_schema(200)
        expect(response.parsed_body['systems']).to eq(%w[chat links])

        create_agent(name: 'Links', email: 'links@example.com', systems: %w[links])
        expect(response.parsed_body['systems']).to eq(%w[links])

        get "/api/v1/accounts/#{account.id}/agents", headers: admin.create_new_auth_token, as: :json
        expect(response.parsed_body.to_h { |item| [item['id'], item['systems']] })
          .to include(admin.id => %w[chat social links], agent.id => %w[chat links])
      end
    end

    it 'does not give nor show the short links where the installation has no address for them' do
      with_modified_env(SHORT_LINKS_DOMAIN: 'go.example.com') { account_user.update!(systems: %w[chat links]) }

      with_modified_env(SHORT_LINKS_DOMAIN: nil) do
        get "/api/v1/accounts/#{account.id}/agents", headers: admin.create_new_auth_token, as: :json
        expect(response.parsed_body.to_h { |item| [item['id'], item['systems']] }).to eq(admin.id => %w[chat social], agent.id => %w[chat])

        update_agent(agent, systems: %w[social links])
        expect(response.parsed_body['systems']).to eq(%w[social])
        expect(account_user.reload.systems).to eq(%w[social links])

        update_agent(agent, systems: %w[links])
        expect(response).to have_http_status(:unprocessable_content)

        create_agent(name: 'Links', email: 'links@example.com', systems: %w[links])
        expect(response).to have_http_status(:unprocessable_content)
        expect(User.from_email('links@example.com')).to be_nil
      end
    end

    it 'refuses it to who is not an administrator' do
      update_agent(agent, by: agent, systems: %w[chat])

      expect(response).to have_http_status(:unauthorized)
      expect(account_user.reload.systems).to eq(%w[chat social])
    end
  end
end
