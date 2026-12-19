require 'rails_helper'

RSpec.describe 'CRM company memory API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent_user) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/company_memories" }

  def auth(user = admin)
    { headers: user.create_new_auth_token, as: :json }
  end

  it 'creates, lists, edits, turns off and deletes a fact' do
    post path, params: { content: 'Abrimos às 9h.', valid_until: '2099-12-31', source: 'ai_suggestion' }, **auth

    expect(response).to have_http_status(:created)
    fact = CrmCompanyMemory.last
    expect(fact).to have_attributes(content: 'Abrimos às 9h.', source: 'manual', created_by: admin, updated_by: admin)

    get path, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload']).to match(
      [a_hash_including('id' => fact.id, 'content' => 'Abrimos às 9h.', 'active' => true, 'valid_until' => '2099-12-31', 'expired' => false,
                        'updated_by' => admin.available_name)]
    )
    expect(response.parsed_body['meta']).to eq('max_content' => 300, 'max_items' => 30)

    patch "#{path}/#{fact.id}", params: { content: 'Abrimos às 8h.', active: false, valid_until: nil }, **auth
    expect(response.parsed_body['payload']).to include('content' => 'Abrimos às 8h.', 'active' => false, 'valid_until' => nil)

    delete "#{path}/#{fact.id}", headers: admin.create_new_auth_token
    expect(response).to have_http_status(:no_content)
    expect(CrmCompanyMemory.count).to eq(0)
  end

  it 'rejects invalid data with a readable message' do
    post path, params: { content: '', valid_until: '2027-02-31' }, **auth

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['message']).to include(CrmCompanyMemory.error_text(:content_blank), CrmCompanyMemory.error_text(:valid_until_invalid))
    expect(response.parsed_body['attributes']).to contain_exactly('content', 'valid_until')
  end

  it 'is for administrators only and never reaches another account' do
    get path, headers: agent_user.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)
    post path, params: { content: 'Abrimos às 9h.' }, **auth(agent_user)
    expect(response).to have_http_status(:unauthorized)

    foreign = create(:crm_company_memory)
    patch "#{path}/#{foreign.id}", params: { content: 'Outra' }, **auth
    expect(response).to have_http_status(:not_found)
    expect(CrmCompanyMemory.where(account: account)).to be_empty
  end

  it 'is off with the AI agents resource' do
    allow(AccountModules).to receive(:enabled?).and_call_original
    allow(AccountModules).to receive(:enabled?).with(account, 'ai_agents').and_return(false)
    get path, headers: admin.create_new_auth_token
    expect(response).to have_http_status(:forbidden)
  end
end
