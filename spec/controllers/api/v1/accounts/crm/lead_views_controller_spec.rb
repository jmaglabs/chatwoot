require 'rails_helper'

RSpec.describe 'Saved views of the leads page API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:other_agent) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/lead_views" }

  def json
    response.parsed_body
  end

  def create_view(user, **attributes)
    CrmLeadView.create!(account: account, user: user, name: 'Visão', **attributes)
  end

  it 'saves a view with known filters and lists own and shared views by name' do
    post path, params: { name: '  Quentes do Prospector ', shared: true, filters: { tab: 'hot', lead_origin: 'prospector' } },
               headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:created)
    expect(json).to include('name' => 'Quentes do Prospector', 'shared' => true, 'can_manage' => true,
                            'filters' => { 'tab' => 'hot', 'lead_origin' => 'prospector' })

    create_view(other_agent, name: 'atrasados da Bia', shared: true, filters: { lead_next_step: 'overdue' })
    create_view(other_agent, name: 'Só minha', shared: false)
    CrmLeadView.create!(account: create(:account), user: create(:user), name: 'Outra conta', shared: true)

    get path, headers: agent.create_new_auth_token, as: :json
    expect(json['payload'].pluck('name')).to eq(['atrasados da Bia', 'Quentes do Prospector'])
    expect(json['payload'].pluck('can_manage')).to eq([false, true])
  end

  it 'refuses a view without a name, with an unknown filter or over the limit' do
    post path, params: { name: ' ', filters: {} }, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_content)
    expect(json['message']).to eq(I18n.t('crm_lead_views.errors.name_blank'))

    post path, params: { name: 'Errada', filters: { tab: 'maybe' } }, headers: agent.create_new_auth_token, as: :json
    expect(json['message']).to eq(I18n.t('crm_lead_views.errors.filters_invalid'))

    CrmLeadView::MAX_PER_USER.times { |index| create_view(agent, name: "Visão #{index}") }
    post path, params: { name: 'Mais uma' }, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_content)
    expect(CrmLeadView.count).to eq(CrmLeadView::MAX_PER_USER)
  end

  it 'lets only who saved it or an administrator change or remove a view' do
    view = create_view(other_agent, shared: true)

    patch "#{path}/#{view.id}", params: { name: 'Minha agora' }, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
    delete "#{path}/#{view.id}", headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)

    patch "#{path}/#{view.id}", params: { name: 'Do time', filters: { tab: 'cold' } }, headers: admin.create_new_auth_token, as: :json
    expect(view.reload).to have_attributes(name: 'Do time', filters: { 'tab' => 'cold' })

    delete "#{path}/#{view.id}", headers: other_agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:no_content)
    expect(CrmLeadView.exists?(view.id)).to be(false)
  end

  it 'hides the personal views of others' do
    view = create_view(other_agent, shared: false)

    patch "#{path}/#{view.id}", params: { name: 'Achei' }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
  end
end
