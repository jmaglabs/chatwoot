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
    expect(response.parsed_body['meta']).to include('max_content' => 20_000, 'max_items' => 300)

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

  describe 'what an external AI wrote' do
    let(:access) { create(:crm_ai_mcp_access, account: account, created_by: admin) }
    let(:original) { create(:crm_knowledge_item, account: account, title: 'Entrega', content: 'Até 5 dias.') }
    let!(:waiting) do
      create(:crm_knowledge_item, account: account, title: 'Entrega', content: 'Até 3 dias.', source: 'mcp', active: false,
                                  mcp_access: access, replaces: original)
    end

    def listed
      get path, headers: admin.create_new_auth_token
      response.parsed_body['payload'].find { |item| item['id'] == waiting.id }
    end

    def turn_on(revision)
      patch "#{path}/#{waiting.id}", params: { active: true, revision: revision }.compact, headers: admin.create_new_auth_token, as: :json
    end

    it 'goes on with the revision that was read and takes the place of the article' do
      read = listed
      expect(read).to include('replaces_title' => 'Entrega', 'replaces_changed' => false)

      turn_on(read['revision'])

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['payload']).to include('active' => true, 'revision' => nil)
      expect(original.reload).not_to be_active
    end

    it 'stays off when the text changed after it was read, or was not read' do
      read = listed['revision']
      travel(1.second) { waiting.update!(content: 'Até 30 dias.') }

      [read, nil].each do |revision|
        turn_on(revision)
        expect(response).to have_http_status(:conflict)
        expect(response.parsed_body['message']).to eq(I18n.t('crm_knowledge.errors.changed_since_read'))
      end
      expect(waiting.reload).not_to be_active
      expect(original.reload).to be_active
    end

    it 'says when the article it replaces changed after the proposal' do
      read = listed['revision']
      travel(1.minute) { original.update!(content: 'Até 4 dias.') }

      turn_on(read)
      expect(response).to have_http_status(:conflict)

      expect(listed['replaces_changed']).to be(true)
      turn_on(listed['revision'])
      expect(response).to have_http_status(:ok)
    end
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
