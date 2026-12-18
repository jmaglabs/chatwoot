require 'rails_helper'

RSpec.describe 'Contact CRM opt-out API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:contact) { create(:contact, account: account) }
  let(:url) { "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/crm_opt_out" }

  describe 'GET' do
    it 'tells that the contact is not opted out' do
      get url, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('contact_id' => contact.id, 'opted_out' => false, 'reason' => nil, 'can_remove' => false)
    end

    it 'shows the opt-out details, and that admins can remove it' do
      CrmContactOptOut.mark!(contact, reason: 'keyword', keyword: 'SAIR')

      get url, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to include('opted_out' => true, 'reason' => 'keyword', 'keyword' => 'SAIR', 'created_by' => nil,
                                              'can_remove' => true)
    end

    it 'tells when the customer stopped marketing on WhatsApp' do
      create(:whatsapp_marketing_preference, contact: contact, changed_at: Time.utc(2026, 12, 18, 12))

      get url, headers: agent.create_new_auth_token, as: :json

      expect(response.parsed_body).to include('opted_out' => false, 'marketing_opted_out_at' => '2026-12-18T12:00:00Z')
    end

    it 'hides contacts of another account' do
      other_contact = create(:contact)

      get "/api/v1/accounts/#{account.id}/contacts/#{other_contact.id}/crm_opt_out", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end

    it 'refuses users of another account and anonymous users' do
      other_admin = create(:user, account: create(:account), role: :administrator)

      get url, headers: other_admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      get url, as: :json
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'POST' do
    it 'lets an agent mark the contact manually' do
      post url, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:created)
      expect(response.parsed_body).to include('opted_out' => true, 'reason' => 'manual', 'created_by' => { 'id' => agent.id, 'name' => agent.name })
      expect(CrmContactOptOut.opted_out?(contact)).to be(true)
    end

    it 'is idempotent' do
      CrmContactOptOut.mark!(contact, reason: 'keyword', keyword: 'PARAR')

      post url, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('reason' => 'keyword', 'keyword' => 'PARAR')
      expect(CrmContactOptOut.count).to eq(1)
    end

    it 'records api as the reason with an access token' do
      post url, headers: { api_access_token: admin.access_token.token }, as: :json

      expect(response).to have_http_status(:created)
      expect(CrmContactOptOut.last).to have_attributes(reason: 'api', created_by_id: admin.id)
    end

    it 'hides contacts of another account' do
      post "/api/v1/accounts/#{account.id}/contacts/#{create(:contact).id}/crm_opt_out", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
      expect(CrmContactOptOut.count).to eq(0)
    end
  end

  describe 'DELETE' do
    before { CrmContactOptOut.mark!(contact, reason: 'keyword', keyword: 'SAIR') }

    it 'lets an administrator remove the mark' do
      delete url, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('opted_out' => false)
      expect(CrmContactOptOut.opted_out?(contact)).to be(false)
    end

    it 'does not let an agent remove it' do
      delete url, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(CrmContactOptOut.opted_out?(contact)).to be(true)
    end

    it 'refuses users of another account' do
      other_admin = create(:user, account: create(:account), role: :administrator)

      delete url, headers: other_admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(CrmContactOptOut.opted_out?(contact)).to be(true)
    end
  end
end
