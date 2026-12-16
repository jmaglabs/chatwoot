require 'rails_helper'

RSpec.describe 'CRM funnels API', type: :request do
  include_context 'with crm funnel users'

  describe 'GET /api/v1/accounts/:account_id/crm/funnels' do
    let!(:admin_only_funnel) { create(:crm_funnel, account: account, name: 'Somente admins') }

    before { create(:crm_task, funnel: funnel, stage: funnel.stages.first) }

    it 'requires a login' do
      get "#{crm_path}/funnels"

      expect(response).to have_http_status(:unauthorized)
    end

    it 'lists every funnel with stages and counts for admins' do
      get "#{crm_path}/funnels", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      payload = response.parsed_body['payload']
      expect(payload.pluck('id')).to contain_exactly(funnel.id, admin_only_funnel.id)
      board = payload.find { |item| item['id'] == funnel.id }
      expect(board['stages'].pluck('name')).to eq(['Novo', 'Em andamento', 'Ganho', 'Perdido'])
      expect(board).to include('tasks_count' => 1, 'open_tasks_count' => 1, 'member_ids' => [member.id], 'auto_create_tasks' => false)
    end

    it 'lists only the funnels an agent is a member of' do
      get "#{crm_path}/funnels", headers: member.create_new_auth_token, as: :json

      expect(response.parsed_body['payload'].pluck('id')).to eq([funnel.id])
    end

    it 'lists nothing for an agent outside every funnel' do
      get "#{crm_path}/funnels", headers: outsider.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['payload']).to eq([])
    end

    it 'refuses users of another account' do
      get "#{crm_path}/funnels", headers: other_admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'GET /api/v1/accounts/:account_id/crm/funnels/:id' do
    it 'shows the funnel to admins and members' do
      [admin, member].each do |user|
        get "#{crm_path}/funnels/#{funnel.id}", headers: user.create_new_auth_token, as: :json

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body['name']).to eq(funnel.name)
      end
    end

    it 'hides the funnel from non-members' do
      get "#{crm_path}/funnels/#{funnel.id}", headers: outsider.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end

    it 'hides the funnel from other accounts' do
      other_account = other_admin.accounts.first
      get "/api/v1/accounts/#{other_account.id}/crm/funnels/#{funnel.id}", headers: other_admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end

    it 'requires a login' do
      get "#{crm_path}/funnels/#{funnel.id}"

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'POST /api/v1/accounts/:account_id/crm/funnels' do
    it 'creates a funnel from a template' do
      post "#{crm_path}/funnels", params: { name: 'Vendas', description: 'Leads do site', template: 'sales' },
                                  headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:created)
      body = response.parsed_body
      expect(body['template']).to eq('sales')
      expect(body['stages'].pluck('kind')).to eq(%w[open open open open won lost])
      expect(CrmFunnel.find(body['id']).description).to eq('Leads do site')
    end

    it 'explains invalid names' do
      post "#{crm_path}/funnels", params: { name: funnel.name.upcase }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_funnels.errors.name_taken'))
    end

    it 'is not allowed for agents' do
      post "#{crm_path}/funnels", params: { name: 'Novo funil' }, headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(CrmFunnel.where(name: 'Novo funil')).not_to exist
    end

    it 'is not allowed for other accounts or anonymous users' do
      post "#{crm_path}/funnels", params: { name: 'Novo funil' }, headers: other_admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      post "#{crm_path}/funnels", params: { name: 'Novo funil' }, as: :json
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'PATCH /api/v1/accounts/:account_id/crm/funnels/:id' do
    it 'updates the name and the automations' do
      patch "#{crm_path}/funnels/#{funnel.id}", params: { name: 'Pós-venda', auto_create_tasks: true },
                                                headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(funnel.reload).to have_attributes(name: 'Pós-venda', auto_create_tasks: true, auto_assign_task: false)
    end

    it 'is not allowed for members' do
      patch "#{crm_path}/funnels/#{funnel.id}", params: { name: 'X' }, headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(funnel.reload.name).not_to eq('X')
    end

    it 'is hidden from non-members and refused for other accounts' do
      patch "#{crm_path}/funnels/#{funnel.id}", params: { name: 'X' }, headers: outsider.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)

      patch "#{crm_path}/funnels/#{funnel.id}", params: { name: 'X' }, headers: other_admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'event routes' do
    let(:funnel_path) { "#{crm_path}/funnels/#{funnel.id}" }
    let(:stage) { funnel.stages.second }

    it 'starts empty in the funnel data' do
      get funnel_path, headers: member.create_new_auth_token, as: :json

      expect(response.parsed_body['event_routes']).to eq({})
    end

    it 'replaces the routes, ignoring events without a stage' do
      funnel.update!(event_routes: { 'lead_received' => funnel.stages.first.id })

      patch funnel_path, params: { event_routes: { customer_replied: stage.id.to_s, case_opened: stage.id, conversation_resolved: '' } },
                         headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['event_routes']).to eq('customer_replied' => stage.id, 'case_opened' => stage.id)
      expect(funnel.reload.event_routes).to eq('customer_replied' => stage.id, 'case_opened' => stage.id)
    end

    it 'clears every route with an empty map' do
      funnel.update!(event_routes: { 'lead_received' => stage.id })

      patch funnel_path, params: { event_routes: {} }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(funnel.reload.event_routes).to eq({})

      funnel.update!(event_routes: { 'lead_received' => stage.id })
      patch funnel_path, params: { event_routes: { lead_received: nil } }, headers: admin.create_new_auth_token, as: :json

      expect(funnel.reload.event_routes).to eq({})
    end

    it 'keeps the routes when the field is not sent' do
      funnel.update!(event_routes: { 'lead_received' => stage.id })

      patch funnel_path, params: { name: 'Outro nome' }, headers: admin.create_new_auth_token, as: :json

      expect(funnel.reload.event_routes).to eq('lead_received' => stage.id)
    end

    it 'refuses unknown events and stages of other funnels or accounts' do
      other_stage = create(:crm_funnel, :with_stages, account: account).stages.first
      foreign_stage = create(:crm_funnel, :with_stages).stages.first

      [{ message_deleted: stage.id }, { case_opened: other_stage.id }, { case_opened: foreign_stage.id }].each do |routes|
        patch funnel_path, params: { event_routes: routes }, headers: admin.create_new_auth_token, as: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['attributes']).to eq(['event_routes'])
      end
      expect(funnel.reload.event_routes).to eq({})
    end

    it 'is not allowed for members, non-members, other accounts or anonymous users' do
      routes = { event_routes: { case_opened: stage.id } }

      patch funnel_path, params: routes, headers: member.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      patch funnel_path, params: routes, headers: outsider.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)

      patch funnel_path, params: routes, headers: other_admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      patch funnel_path, params: routes, as: :json
      expect(response).to have_http_status(:unauthorized)

      expect(funnel.reload.event_routes).to eq({})
    end
  end

  describe 'DELETE /api/v1/accounts/:account_id/crm/funnels/:id' do
    it 'deletes the funnel with its cards' do
      create(:crm_task, funnel: funnel, stage: funnel.stages.first)

      delete "#{crm_path}/funnels/#{funnel.id}", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(CrmFunnel.exists?(funnel.id)).to be(false)
      expect(CrmTask.where(funnel_id: funnel.id)).not_to exist
    end

    it 'is not allowed for members and non-members' do
      delete "#{crm_path}/funnels/#{funnel.id}", headers: member.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      delete "#{crm_path}/funnels/#{funnel.id}", headers: outsider.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)
      expect(CrmFunnel.exists?(funnel.id)).to be(true)
    end

    it 'requires a login' do
      delete "#{crm_path}/funnels/#{funnel.id}"

      expect(response).to have_http_status(:unauthorized)
    end
  end
end
