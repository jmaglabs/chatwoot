require 'rails_helper'

RSpec.describe 'CRM contact memory API', type: :request do
  let(:account) { create(:account) }
  let(:agent_user) { create(:user, account: account, role: :agent, name: 'Ana') }
  let(:contact) { create(:contact, account: account) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/contact_memories" }

  it 'lets an agent add, list and edit notes of a contact' do
    post path, params: { contact_id: contact.id, content: 'Tem dois filhos.' }, headers: agent_user.create_new_auth_token, as: :json

    expect(response).to have_http_status(:created)
    memory = CrmContactMemory.last
    expect(memory).to have_attributes(contact: contact, account: account, created_by: agent_user, source: 'manual')
    expect(response.parsed_body['payload']).to include('content' => 'Tem dois filhos.', 'created_by' => 'Ana')

    get path, params: { contact_id: contact.id }, headers: agent_user.create_new_auth_token
    expect(response.parsed_body['payload'].pluck('id')).to eq([memory.id])
    expect(response.parsed_body['meta']).to include('max_content' => 500, 'max_items' => 30)

    patch "#{path}/#{memory.id}", params: { contact_id: contact.id, content: 'Tem três filhos.' },
                                  headers: agent_user.create_new_auth_token, as: :json
    expect(memory.reload.content).to eq('Tem três filhos.')
  end

  it 'tells the notes of the AI and where they came from; changing one makes it of the team', :aggregate_failures do
    conversation = create(:conversation, account: account, contact: contact)
    memory = create(:crm_contact_memory, :of_ai, account: account, contact: contact, source_conversation: conversation)

    get path, params: { contact_id: contact.id }, headers: agent_user.create_new_auth_token
    expect(response.parsed_body['payload'].sole).to include('source' => 'ai', 'kind' => 'fact', 'channel' => 'Channel::WebWidget',
                                                            'created_by' => nil, 'updated_at' => memory.updated_at.to_i)
    expect(response.parsed_body['meta']).to include('max_ai_items' => 20)

    patch "#{path}/#{memory.id}", params: { contact_id: contact.id, content: 'Corrigida.' }, headers: agent_user.create_new_auth_token, as: :json
    expect(response.parsed_body['payload']).to include('content' => 'Corrigida.', 'source' => 'manual', 'created_by' => 'Ana')
  end

  it 'removes a note' do
    memory = create(:crm_contact_memory, account: account, contact: contact)

    delete "#{path}/#{memory.id}", params: { contact_id: contact.id }, headers: agent_user.create_new_auth_token, as: :json
    expect(response).to have_http_status(:no_content)
    expect(CrmContactMemory.count).to eq(0)
  end

  it 'rejects an empty note' do
    post path, params: { contact_id: contact.id, content: ' ' }, headers: agent_user.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['message']).to eq(I18n.t('crm_contact_memories.errors.content_blank'))
  end

  it 'never reaches contacts or notes of another account' do
    foreign_contact = create(:contact)
    post path, params: { contact_id: foreign_contact.id, content: 'X' }, headers: agent_user.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)

    other = create(:crm_contact_memory, account: account, contact: create(:contact, account: account))
    delete "#{path}/#{other.id}", params: { contact_id: contact.id }, headers: agent_user.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
    expect(CrmContactMemory.exists?(other.id)).to be(true)
  end
end
