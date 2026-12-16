require 'rails_helper'

RSpec.describe 'CRM funnel stages API', type: :request do
  include_context 'with crm funnel users'

  let(:stages_path) { "#{crm_path}/funnels/#{funnel.id}/stages" }
  let(:first_stage) { funnel.stages.first }

  describe 'GET stages' do
    it 'lists the stages in order for admins and members' do
      [admin, member].each do |user|
        get stages_path, headers: user.create_new_auth_token, as: :json

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body['payload'].pluck('position')).to eq([0, 1, 2, 3])
      end
    end

    it 'is hidden from non-members, other accounts and anonymous users' do
      get stages_path, headers: outsider.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)

      get stages_path, headers: other_admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      get stages_path
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'POST stages' do
    it 'adds a stage at the end' do
      post stages_path, params: { name: 'Follow-up', color: '#14B8A6' }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:created)
      expect(response.parsed_body).to include('name' => 'Follow-up', 'color' => '#14B8A6', 'kind' => 'open', 'position' => 4)
    end

    it 'refuses a second won stage' do
      post stages_path, params: { name: 'Fechado', kind: 'won' }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_funnels.errors.won_stage_taken'))
    end

    it 'is not allowed for members' do
      post stages_path, params: { name: 'Follow-up' }, headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'PATCH stages/:id' do
    it 'renames and recolors a stage' do
      patch "#{stages_path}/#{first_stage.id}", params: { name: 'Entrada', color: '#6366F1' }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(first_stage.reload).to have_attributes(name: 'Entrada', color: '#6366F1')
    end

    it 'is not allowed for members or non-members' do
      patch "#{stages_path}/#{first_stage.id}", params: { name: 'X' }, headers: member.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      patch "#{stages_path}/#{first_stage.id}", params: { name: 'X' }, headers: outsider.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'DELETE stages/:id' do
    it 'deletes an empty stage' do
      delete "#{stages_path}/#{first_stage.id}", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(funnel.stages.reload.map(&:position)).to eq([0, 1, 2])
    end

    it 'asks where the cards should go' do
      create(:crm_task, funnel: funnel, stage: first_stage)

      delete "#{stages_path}/#{first_stage.id}", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_funnels.errors.stage_has_tasks'))
    end

    it 'moves the cards to the chosen stage' do
      task = create(:crm_task, funnel: funnel, stage: first_stage)
      target = funnel.stages.second

      delete "#{stages_path}/#{first_stage.id}", params: { move_to_stage_id: target.id }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(task.reload.stage).to eq(target)
    end

    it 'is not allowed for members' do
      delete "#{stages_path}/#{first_stage.id}", headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(CrmFunnelStage.exists?(first_stage.id)).to be(true)
    end
  end

  describe 'POST stages/reorder' do
    it 'saves the new order' do
      new_order = funnel.stages.map(&:id).reverse

      post "#{stages_path}/reorder", params: { stage_ids: new_order }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['payload'].pluck('id')).to eq(new_order)
      expect(funnel.stages.reload.map(&:id)).to eq(new_order)
    end

    it 'needs every stage of the funnel' do
      post "#{stages_path}/reorder", params: { stage_ids: [first_stage.id] }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_funnels.errors.reorder_invalid'))
    end

    it 'is not allowed for members' do
      post "#{stages_path}/reorder", params: { stage_ids: funnel.stages.map(&:id).reverse }, headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end
end
