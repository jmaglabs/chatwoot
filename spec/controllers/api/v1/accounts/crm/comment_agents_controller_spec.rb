require 'rails_helper'

# The AI is always simulated.
RSpec.describe 'CRM comment agent API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:team_member) { create(:user, account: account, role: :agent) }
  let(:base) { "/api/v1/accounts/#{account.id}/crm/comment_agent" }
  let(:client) { instance_double(Crm::Ai::Client, blocked_reason: nil, provider: main) }
  let(:main) { Crm::Ai::AccountProvider.new(account, provider: 'openai', model: 'gpt-6-luna', key: nil) }

  before { allow(Crm::Ai::Client).to receive(:new).and_return(client) }

  def body
    response.parsed_body
  end

  def update(user: admin, **params)
    put base, params: params, headers: user.create_new_auth_token, as: :json
  end

  it 'is born off, and only who manages the agents of AI sees or changes it' do
    get base, headers: team_member.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)
    update(user: team_member, enabled: true)
    expect(response).to have_http_status(:unauthorized)

    get base, headers: admin.create_new_auth_token
    expect(body['payload']).to include('enabled' => false, 'team_topics' => %w[complaint price], 'knowledge_scope' => 'all')
    expect(InstagramCommentAgent.count).to eq(0)
  end

  it 'saves the settings' do
    update(enabled: true, instructions: ' Seja breve. ', team_topics: %w[price nothing])

    expect(response).to have_http_status(:ok)
    expect(InstagramCommentAgent.for(account)).to have_attributes(enabled: true, instructions: 'Seja breve.', team_topics: ['price'])
  end

  it 'refuses a knowledge choice that is empty or of another account' do
    update(knowledge_scope: 'selected')
    expect(response).to have_http_status(:unprocessable_entity)

    item = create(:crm_knowledge_item)
    update(knowledge_scope: 'selected', knowledge_item_ids: [item.id])
    expect(response).to have_http_status(:unprocessable_entity)
  end

  it 'writes a test reply with what is on the screen, without saving or publishing' do
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: { topic: 'other', reply: 'Temos!' }.to_json, usage: nil))

    post "#{base}/test", params: { text: 'Tem azul?', instructions: 'Só azul.' }, headers: admin.create_new_auth_token, as: :json

    expect(body['payload']).to eq('reply' => 'Temos!', 'note' => nil)
    expect(client).to have_received(:chat).with(hash_including(system: include('Só azul.')))
    expect(InstagramCommentAgent.count).to eq(0)
  end

  it 'does not call the AI for a test without text' do
    allow(client).to receive(:chat)
    post "#{base}/test", params: { text: ' ' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(client).not_to have_received(:chat)
  end
end
