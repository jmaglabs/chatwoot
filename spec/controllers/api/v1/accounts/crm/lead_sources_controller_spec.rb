require 'rails_helper'

RSpec.describe 'CRM lead sources API', type: :request do
  include_context 'with crm funnel users'

  let(:path) { "#{crm_path}/lead_sources" }
  let(:stage) { funnel.stages.first }
  let!(:source) { create(:crm_lead_source, funnel: funnel, account: account, stage: stage, name: 'Site') }

  describe 'GET /api/v1/accounts/:account_id/crm/lead_sources' do
    it 'requires a login' do
      get path

      expect(response).to have_http_status(:unauthorized)
    end

    it 'lists the sources with the public address for admins' do
      create(:crm_lead_source)

      with_modified_env FRONTEND_URL: 'https://app.example.com' do
        get path, headers: admin.create_new_auth_token, as: :json
      end

      expect(response).to have_http_status(:ok)
      payload = response.parsed_body['payload']
      expect(payload.pluck('id')).to eq([source.id])
      expect(payload.first).to include(
        'name' => 'Site', 'funnel_id' => funnel.id, 'funnel_name' => funnel.name, 'stage_id' => stage.id,
        'stage_name' => stage.name, 'active' => false, 'received_count' => 0,
        'public_url' => "https://app.example.com/crm/leads/#{source.token}"
      )
    end

    it 'is refused to agents' do
      get path, headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'is refused to users of another account' do
      get path, headers: other_admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'GET /api/v1/accounts/:account_id/crm/lead_sources/:id' do
    it 'shows the source with the mapping fields' do
      get "#{path}/#{source.id}", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['mapping_fields']).to eq(CrmLeadSource::MAPPING_FIELDS)
      expect(response.parsed_body['default_keys']['phone']).to include('whatsapp')
    end

    it 'answers 404 for a source of another account' do
      other_source = create(:crm_lead_source)

      get "#{path}/#{other_source.id}", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'POST /api/v1/accounts/:account_id/crm/lead_sources' do
    let(:inbox) { create(:inbox, account: account) }
    let(:params) do
      { name: 'Landing page', funnel_id: funnel.id, stage_id: funnel.stages.second.id, inbox_id: inbox.id,
        default_assignee_id: admin.id, labels: ['site'], active: true, field_mapping: { email: 'contact.email' } }
    end

    before { create(:label, account: account, title: 'site') }

    it 'creates the source for admins' do
      post path, params: params, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:created)
      created = CrmLeadSource.find(response.parsed_body['id'])
      expect(created).to have_attributes(account_id: account.id, name: 'Landing page', inbox_id: inbox.id, labels: ['site'],
                                         active: true, field_mapping: { 'email' => 'contact.email' })
      expect(created.token.length).to be >= 32
    end

    it 'explains what is wrong' do
      post path, params: params.merge(stage_id: create(:crm_funnel, :with_stages, account: account).stages.first.id),
                 headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['attributes']).to include('stage')
    end

    it 'refuses a funnel of another account' do
      other_funnel = create(:crm_funnel, :with_stages)

      post path, params: params.merge(funnel_id: other_funnel.id, stage_id: other_funnel.stages.first.id),
                 headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'is refused to agents' do
      post path, params: params, headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(CrmLeadSource.where(name: 'Landing page')).to be_empty
    end
  end

  describe 'PATCH /api/v1/accounts/:account_id/crm/lead_sources/:id' do
    it 'updates the source for admins' do
      patch "#{path}/#{source.id}", params: { name: 'Site novo', active: true, field_mapping: {} },
                                    headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(source.reload).to have_attributes(name: 'Site novo', active: true)
    end

    it 'is refused to agents' do
      patch "#{path}/#{source.id}", params: { active: true }, headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(source.reload.active).to be(false)
    end

    it 'answers 404 for a source of another account' do
      other_source = create(:crm_lead_source)

      patch "#{path}/#{other_source.id}", params: { active: true }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
      expect(other_source.reload.active).to be(false)
    end
  end

  describe 'DELETE /api/v1/accounts/:account_id/crm/lead_sources/:id' do
    it 'deletes the source and its deliveries' do
      create(:crm_lead_source_event, lead_source: source)

      delete "#{path}/#{source.id}", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(CrmLeadSource.exists?(source.id)).to be(false)
      expect(CrmLeadSourceEvent.where(lead_source_id: source.id)).to be_empty
    end

    it 'is refused to agents' do
      delete "#{path}/#{source.id}", headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(CrmLeadSource.exists?(source.id)).to be(true)
    end
  end

  describe 'POST /api/v1/accounts/:account_id/crm/lead_sources/:id/test' do
    it 'creates the test lead' do
      post "#{path}/#{source.id}/test", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:created)
      expect(response.parsed_body).to include('status' => 'test')
      expect(response.parsed_body['task']).to include('title' => 'Lead de teste')
    end

    it 'is refused to agents' do
      expect { post "#{path}/#{source.id}/test", headers: member.create_new_auth_token, as: :json }.not_to change(CrmTask, :count)

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'POST /api/v1/accounts/:account_id/crm/lead_sources/:id/regenerate_token' do
    it 'gives the source a new address' do
      old_token = source.token

      post "#{path}/#{source.id}/regenerate_token", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(source.reload.token).not_to eq(old_token)
      expect(response.parsed_body['public_url']).to end_with("/crm/leads/#{source.token}")
    end

    it 'is refused to agents' do
      old_token = source.token

      post "#{path}/#{source.id}/regenerate_token", headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(source.reload.token).to eq(old_token)
    end
  end

  describe 'GET /api/v1/accounts/:account_id/crm/lead_sources/:id/events' do
    it 'lists the last 50 deliveries, newest first' do
      create_list(:crm_lead_source_event, 51, lead_source: source, created_at: 2.hours.ago)
      newest = create(:crm_lead_source_event, lead_source: source, status: :rejected, error_code: 'missing_contact_data')

      get "#{path}/#{source.id}/events", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      payload = response.parsed_body['payload']
      expect(payload.size).to eq(50)
      expect(payload.first).to include('id' => newest.id, 'status' => 'rejected', 'error_code' => 'missing_contact_data')
    end

    it 'is refused to agents' do
      get "#{path}/#{source.id}/events", headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end
end
