require 'rails_helper'

RSpec.describe 'CRM knowledge base API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent_user) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/knowledge_items" }

  it 'creates, lists, edits, turns off and deletes an article' do
    post path, params: { title: 'Entrega', content: 'Até 5 dias.', source: 'ai_suggestion' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:created)
    item = CrmKnowledgeItem.last
    expect(item).to have_attributes(title: 'Entrega', source: 'manual', created_by: admin, updated_by: admin)

    get path, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].pluck('id', 'title', 'active')).to eq([[item.id, 'Entrega', true]])
    expect(response.parsed_body['meta']).to include('max_content' => 4000, 'max_items' => 300)

    patch "#{path}/#{item.id}", params: { content: 'Até 3 dias.', active: false }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['payload']).to include('content' => 'Até 3 dias.', 'active' => false)

    delete "#{path}/#{item.id}", headers: admin.create_new_auth_token
    expect(response).to have_http_status(:no_content)
    expect(CrmKnowledgeItem.count).to eq(0)
  end

  it 'says which agent is the only one to read an article' do
    agent = create(:crm_ai_agent, account: account, name: 'Luna')
    create(:crm_knowledge_item, account: account, crm_ai_agent: agent)

    get path, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].first).to include('crm_ai_agent_id' => agent.id, 'crm_ai_agent_name' => 'Luna')
  end

  it 'rejects invalid data with a readable message' do
    post path, params: { title: '', content: '' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['message']).to include(I18n.t('crm_knowledge.errors.title_blank'))
    expect(response.parsed_body['attributes']).to include('title', 'content')
  end

  it 'is for administrators only and never shows another account' do
    get path, headers: agent_user.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)

    foreign = create(:crm_knowledge_item)
    patch "#{path}/#{foreign.id}", params: { title: 'X' }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
    expect(foreign.reload.title).not_to eq('X')
  end
end
