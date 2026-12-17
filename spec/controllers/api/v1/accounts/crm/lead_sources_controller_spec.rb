require 'rails_helper'

RSpec.describe 'CRM lead sources API', type: :request do
  include_context 'with crm funnel users'

  let(:path) { "#{crm_path}/lead_sources" }
  let!(:source) { create(:crm_lead_source, account: account, name: 'Site') }

  describe 'GET /api/v1/accounts/:account_id/crm/lead_sources' do
    it 'requires a login' do
      get path

      expect(response).to have_http_status(:unauthorized)
    end

    it 'lists the sources with the public address and their rules for admins' do
      create(:crm_lead_source)
      rule = create(:crm_lead_rule, account: account, name: 'Do site', condition_type: 'lead_source', lead_source: source, funnel: funnel)
      any = create(:crm_lead_rule, account: account, name: 'Toda fonte', condition_type: 'lead_source', any_lead_source: true)
      create(:crm_lead_rule, account: account, condition_type: 'lead_source', lead_source: create(:crm_lead_source, account: account))

      with_modified_env FRONTEND_URL: 'https://app.example.com' do
        get path, headers: admin.create_new_auth_token, as: :json
      end

      expect(response).to have_http_status(:ok)
      payload = response.parsed_body['payload']
      site = payload.find { |item| item['id'] == source.id }
      expect(payload.size).to eq(2)
      expect(site).to include('name' => 'Site', 'active' => false, 'received_count' => 0, 'converted_rule_id' => nil,
                              'public_url' => "https://app.example.com/crm/leads/#{source.token}")
      expect(site).not_to include('funnel_id', 'stage_id', 'inbox_id', 'default_assignee_id')
      expect(site['rules']).to eq([
                                    { 'id' => rule.id, 'name' => 'Do site', 'active' => true, 'any_lead_source' => false,
                                      'funnel_name' => funnel.name },
                                    { 'id' => any.id, 'name' => 'Toda fonte', 'active' => true, 'any_lead_source' => true,
                                      'funnel_name' => nil }
                                  ])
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
    let(:params) do
      { name: 'Landing page', labels: ['site'], active: true, field_mapping: { email: 'contact.email' } }
    end

    before { create(:label, account: account, title: 'site') }

    it 'creates the source for admins' do
      post path, params: params, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:created)
      created = CrmLeadSource.find(response.parsed_body['id'])
      expect(created).to have_attributes(account_id: account.id, name: 'Landing page', labels: ['site'],
                                         active: true, field_mapping: { 'email' => 'contact.email' })
      expect(response.parsed_body['rules']).to eq([])
      expect(created.token.length).to be >= 32
    end

    it 'explains what is wrong' do
      post path, params: params.merge(labels: ['inexistente']), headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['attributes']).to include('labels')
    end

    it 'saves the form fields and returns them' do
      fields = [
        { key: 'name', kind: 'standard', enabled: true, required: true, form_key: '' },
        { key: 'notes', kind: 'standard', enabled: false },
        { key: 'cidade', kind: 'custom', label: 'Cidade', type: 'list', options: %w[Recife Natal], enabled: true, required: true,
          form_key: 'city' }
      ]

      post path, params: params.except(:field_mapping).merge(form_fields: fields), headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:created)
      body = response.parsed_body
      expect(body['require_contact_identity']).to be(true)
      expect(body['form_fields'].pluck('key')).to eq(%w[name notes email phone title value cidade])
      expect(body['form_fields'].last).to include('label' => 'Cidade', 'type' => 'list', 'options' => %w[Recife Natal],
                                                  'required' => true, 'form_key' => 'city')
      expect(body['form_fields'].second).to include('enabled' => false)
    end

    it 'explains what is wrong with the form fields' do
      post path, params: params.merge(form_fields: [{ key: 'cidade', kind: 'custom', label: 'Cidade', type: 'list', options: [] }]),
                 headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['attributes']).to include('form_fields')
    end

    it 'ignores funnel, stage, inbox and assignee (they belong to the lead rules)' do
      post path, params: params.merge(funnel_id: funnel.id, stage_id: funnel.stages.first.id, inbox_id: create(:inbox, account: account).id,
                                      default_assignee_id: admin.id),
                 headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:created)
      expect(CrmLeadSource.find(response.parsed_body['id'])).to have_attributes(funnel_id: nil, stage_id: nil, inbox_id: nil,
                                                                                default_assignee_id: nil)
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
    it 'creates the test lead, with the card of the rule' do
      create(:crm_lead_rule, account: account, condition_type: 'lead_source', lead_source: source, funnel: funnel)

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
      newest = create(:crm_lead_source_event, lead_source: source, status: :rejected, error_code: 'missing_required_fields',
                                              error_fields: %w[nome empresa])

      get "#{path}/#{source.id}/events", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      payload = response.parsed_body['payload']
      expect(payload.size).to eq(50)
      expect(payload.first).to include('id' => newest.id, 'status' => 'rejected', 'error_code' => 'missing_required_fields',
                                       'error_fields' => %w[nome empresa])
    end

    it 'is refused to agents' do
      get "#{path}/#{source.id}/events", headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end
end
