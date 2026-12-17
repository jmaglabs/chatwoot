require 'rails_helper'

RSpec.describe 'CRM contact owner API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator, name: 'Bia Admin') }
  let(:agent) { create(:user, account: account, role: :agent, name: 'Ana Vendas') }
  let(:contact) { create(:contact, account: account) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/contact_owner" }

  describe 'GET show' do
    it 'shows no owner by default and lists people only to admins' do
      get path, params: { contact_id: contact.id }, headers: agent.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq('payload' => nil, 'meta' => { 'can_manage' => false, 'people' => [] })

      get path, params: { contact_id: contact.id }, headers: admin.create_new_auth_token
      expect(response.parsed_body['meta']['can_manage']).to be(true)
      expect(response.parsed_body['meta']['people']).to eq([{ 'id' => agent.id, 'name' => 'Ana Vendas' },
                                                            { 'id' => admin.id, 'name' => 'Bia Admin' }])
    end

    it 'does not count a person who left the account' do
      create(:crm_contact_owner, account: account, contact: contact, user: agent)
      AccountUser.find_by(account: account, user: agent).destroy!

      get path, params: { contact_id: contact.id }, headers: admin.create_new_auth_token

      expect(response.parsed_body['payload']).to be_nil
    end

    it 'hides contacts of other accounts and needs a signed-in user of the account' do
      other_contact = create(:contact, account: create(:account))
      get path, params: { contact_id: other_contact.id }, headers: admin.create_new_auth_token
      expect(response).to have_http_status(:not_found)

      get path, params: { contact_id: contact.id }
      expect(response).to have_http_status(:unauthorized)

      get path, params: { contact_id: contact.id }, headers: create(:user).create_new_auth_token
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'PATCH update' do
    it 'lets an admin set and change the owner' do
      patch path, params: { contact_id: contact.id, user_id: agent.id }, headers: admin.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['payload']).to include('user_id' => agent.id, 'name' => 'Ana Vendas', 'assigned_by' => 'Bia Admin')

      patch path, params: { contact_id: contact.id, user_id: admin.id }, headers: admin.create_new_auth_token
      expect(CrmContactOwner.where(contact: contact).pluck(:user_id)).to eq([admin.id])
    end

    it 'refuses agents, people and contacts of other accounts' do
      patch path, params: { contact_id: contact.id, user_id: agent.id }, headers: agent.create_new_auth_token
      expect(response).to have_http_status(:unauthorized)

      patch path, params: { contact_id: contact.id, user_id: create(:user, account: create(:account)).id }, headers: admin.create_new_auth_token
      expect(response).to have_http_status(:not_found)

      other_account = create(:account)
      other_admin = create(:user, account: other_account, role: :administrator)
      patch "/api/v1/accounts/#{other_account.id}/crm/contact_owner", params: { contact_id: contact.id, user_id: other_admin.id },
                                                                      headers: other_admin.create_new_auth_token
      expect(response).to have_http_status(:not_found)
      expect(CrmContactOwner.count).to eq(0)
    end
  end

  describe 'DELETE destroy' do
    before { create(:crm_contact_owner, account: account, contact: contact, user: agent) }

    it 'lets only an admin remove the owner' do
      delete path, params: { contact_id: contact.id }, headers: agent.create_new_auth_token
      expect(response).to have_http_status(:unauthorized)

      delete path, params: { contact_id: contact.id }, headers: admin.create_new_auth_token
      expect(response).to have_http_status(:no_content)
      expect(CrmContactOwner.count).to eq(0)
    end

    it 'goes away with the contact' do
      contact.destroy!
      expect(CrmContactOwner.count).to eq(0)
    end
  end
end
