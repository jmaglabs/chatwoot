require 'rails_helper'

# Dados fictícios.
RSpec.describe 'Contact anonymization API (LGPD)', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:contact) { create(:contact, account: account, name: 'Ana  Fictícia') }
  let(:url) { "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/anonymization" }
  let(:valid) { { reason: 'Pedido do titular (fictício)', confirmation: ' ana fictícia ' } }

  describe 'GET' do
    it 'shows what will change' do
      create(:conversation, account: account, contact: contact)

      get url, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('anonymization' => nil, 'contact_name' => 'Ana  Fictícia')
      expect(response.parsed_body['preview']).to include('conversations' => 1, 'open_conversations' => 1)
    end

    it 'is for administrators only' do
      get url, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'hides contacts of another account' do
      get "/api/v1/accounts/#{account.id}/contacts/#{create(:contact).id}/anonymization", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'POST' do
    it 'starts the work in the background' do
      expect do
        post url, params: valid, headers: admin.create_new_auth_token, as: :json
      end.to have_enqueued_job(Lgpd::AnonymizeContactJob)

      expect(response).to have_http_status(:accepted)
      expect(LgpdAnonymization.sole).to have_attributes(contact_id: contact.id, status: 'pending', requested_by: admin, source: 'manual')
    end

    it 'refuses a wrong name, a blank reason and open conversations', :aggregate_failures do
      post url, params: valid.merge(confirmation: 'Ana'), headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body['error']).to eq('confirmation_mismatch')

      post url, params: valid.merge(reason: ' '), headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body['error']).to eq('reason_required')

      create(:conversation, account: account, contact: contact)
      post url, params: valid, headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body['error']).to eq('open_conversations')
      expect(LgpdAnonymization.count).to eq(0)
    end

    it 'refuses a second run and agents', :aggregate_failures do
      LgpdAnonymization.create!(account: account, contact_id: contact.id, reason: 'Antes', status: 'done')

      post url, params: valid, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:conflict)

      post url, params: valid, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
    end

    it 'starts a failed run again' do
      LgpdAnonymization.create!(account: account, contact_id: contact.id, reason: 'Antes', status: 'failed', error_code: 'internal')

      post url, params: valid, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:accepted)
      expect(LgpdAnonymization.sole).to have_attributes(status: 'pending', error_code: nil, reason: 'Pedido do titular (fictício)')
    end
  end
end
