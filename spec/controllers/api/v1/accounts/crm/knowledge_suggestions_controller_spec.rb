require 'rails_helper'

RSpec.describe 'CRM self-learning queue API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent_user) { create(:user, account: account, role: :agent) }
  let(:conversation) { create(:conversation, account: account) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/knowledge_suggestions" }
  let!(:suggestion) do
    create(:crm_knowledge_suggestion, account: account, title: 'Trocas', content: 'Até 30 dias.', source_conversation: conversation)
  end

  it 'lists the queue with the source conversation' do
    get path, headers: admin.create_new_auth_token

    expect(response.parsed_body['payload'].first).to include('id' => suggestion.id, 'title' => 'Trocas',
                                                             'conversation_display_id' => conversation.display_id)
    expect(response.parsed_body['meta']).to include('self_learning_enabled' => false)
  end

  it 'approves with the edited text and moves it to the history' do
    post "#{path}/#{suggestion.id}/approve", params: { content: 'Até 30 dias com a nota.' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(CrmKnowledgeItem.last).to have_attributes(content: 'Até 30 dias com a nota.', source: 'ai_suggestion')
    expect(response.parsed_body['knowledge_item']).to include('id' => CrmKnowledgeItem.last.id, 'active' => true)

    get path, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload']).to be_empty
    expect(response.parsed_body['history'].first).to include('status' => 'approved', 'reviewed_by' => admin.available_name)
  end

  it 'rejects once and refuses a second review' do
    post "#{path}/#{suggestion.id}/reject", headers: admin.create_new_auth_token, as: :json
    expect(suggestion.reload.status).to eq('rejected')

    post "#{path}/#{suggestion.id}/approve", headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['message']).to eq(I18n.t('crm_knowledge.errors.already_reviewed'))
  end

  it 'is for administrators only and never shows another account' do
    post "#{path}/#{suggestion.id}/approve", headers: agent_user.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)

    foreign = create(:crm_knowledge_suggestion)
    post "#{path}/#{foreign.id}/approve", headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
    expect(CrmKnowledgeItem.count).to eq(0)
  end
end
