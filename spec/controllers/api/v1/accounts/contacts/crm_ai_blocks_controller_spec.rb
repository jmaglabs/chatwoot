require 'rails_helper'

RSpec.describe 'Contact AI block API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:contact) { create(:contact, account: account) }
  let(:url) { "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/crm_ai_block" }

  def audits(action)
    Audited::Audit.where(auditable_type: 'Contact', auditable_id: contact.id, action: action)
  end

  describe 'GET' do
    it 'tells that the AI may answer the contact' do
      get url, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq('contact_id' => contact.id, 'ai_blocked' => false, 'created_at' => nil, 'created_by' => nil)
    end

    it 'shows who blocked the AI' do
      CrmContactAiBlock.block!(contact, created_by: admin)

      get url, headers: agent.create_new_auth_token, as: :json

      expect(response.parsed_body).to include('ai_blocked' => true, 'created_by' => { 'id' => admin.id, 'name' => admin.available_name })
      expect(response.parsed_body['created_at']).to be_present
    end

    it 'hides contacts of another account and refuses other users' do
      get "/api/v1/accounts/#{account.id}/contacts/#{create(:contact).id}/crm_ai_block", headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)

      get url, headers: create(:user, account: create(:account), role: :administrator).create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      get url, as: :json
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'POST' do
    it 'lets an agent block the AI, once, with the audit log', :aggregate_failures do
      post url, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:created)
      expect(response.parsed_body).to include('ai_blocked' => true, 'created_by' => { 'id' => agent.id, 'name' => agent.available_name })
      expect(CrmContactAiBlock.blocked?(contact)).to be(true)
      expect(audits('ai_block').pluck(:user_id, :associated_id)).to eq([[agent.id, account.id]])

      post url, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['created_by']).to include('id' => agent.id)
      expect(CrmContactAiBlock.count).to eq(1)
      expect(audits('ai_block').count).to eq(1)
    end

    it 'gives the conversations the AI held to the team' do
      inbox = create(:inbox, account: account)
      create(:crm_ai_agent, account: account).crm_ai_agent_inboxes.create!(inbox: inbox)
      conversation = create(:conversation, account: account, inbox: inbox, contact: contact)
      expect(conversation).to be_pending

      post url, headers: agent.create_new_auth_token, as: :json

      expect(conversation.reload).to be_open
    end

    it 'does not block a contact of another account' do
      post "/api/v1/accounts/#{account.id}/contacts/#{create(:contact).id}/crm_ai_block", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
      expect(CrmContactAiBlock.count).to eq(0)
    end
  end

  describe 'DELETE' do
    before { CrmContactAiBlock.block!(contact, created_by: admin) }

    it 'lets an agent give the contact back to the AI, with the audit log', :aggregate_failures do
      delete url, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('ai_blocked' => false, 'created_by' => nil)
      expect(CrmContactAiBlock.blocked?(contact)).to be(false)
      expect(audits('ai_unblock').pluck(:user_id)).to eq([agent.id])

      delete url, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
      expect(audits('ai_unblock').count).to eq(1)
    end

    it 'refuses users of another account' do
      delete url, headers: create(:user, account: create(:account), role: :administrator).create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(CrmContactAiBlock.blocked?(contact)).to be(true)
    end
  end
end
