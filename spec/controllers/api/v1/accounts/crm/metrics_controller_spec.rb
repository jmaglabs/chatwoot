require 'rails_helper'

RSpec.describe 'CRM funnel metrics API', type: :request do
  include_context 'with crm funnel users'

  let(:metrics_path) { "#{crm_path}/funnels/#{funnel.id}/metrics" }

  it 'returns the funnel numbers for admins and members' do
    create(:crm_task, funnel: funnel, stage: funnel.stages.first)

    [admin, member].each do |user|
      get metrics_path, params: { days: 7 }, headers: user.create_new_auth_token

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body).to include('days' => 7, 'open_tasks' => 1, 'win_rate' => nil)
      expect(body['stages'].pluck('id')).to eq(funnel.stages.map(&:id))
    end
  end

  it 'is hidden from non-members, other accounts and anonymous users' do
    get metrics_path, headers: outsider.create_new_auth_token
    expect(response).to have_http_status(:not_found)

    get metrics_path, headers: other_admin.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)

    get metrics_path
    expect(response).to have_http_status(:unauthorized)
  end
end
