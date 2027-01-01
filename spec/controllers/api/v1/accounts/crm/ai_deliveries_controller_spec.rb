require 'rails_helper'

RSpec.describe 'CRM AI deliveries and routines API', type: :request do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:attendant) { create(:user, account: account, role: :agent) }
  let(:agent) { create(:crm_ai_agent, account: account) }
  let(:base) { "/api/v1/accounts/#{account.id}/crm" }
  let(:other_agent) { create(:crm_ai_agent, account: create(:account)) }
  let(:routine_params) do
    { title: 'Ideias', request: 'Traga 3 ideias.', agent_id: agent.id, frequency: 'weekly', weekday: 1, hour: 8 }
  end

  def call(verb, path, user: admin, params: {})
    public_send(verb, "#{base}/#{path}", headers: user.create_new_auth_token, params: params, as: :json)
  end

  it 'lists, retries a failed delivery and deletes it' do
    delivery = CrmAiDelivery.hand_out!(agent, title: 'Post', request: 'Escreva.')

    call(:get, 'ai_deliveries')

    expect(response.parsed_body['payload'].sole).to include('title' => 'Post', 'status' => 'queued', 'agent_name' => agent.name)
    expect(response.parsed_body['meta']).to include('count' => 1, 'general_agent_on' => false)

    call(:post, "ai_deliveries/#{delivery.id}/retry")
    expect(response).to have_http_status(:unprocessable_content)

    delivery.fail!('failed')
    expect { call(:post, "ai_deliveries/#{delivery.id}/retry") }.to have_enqueued_job(Crm::AiAgents::DeliveryJob).with(delivery.id)
    expect(delivery.reload.status).to eq('queued')

    call(:delete, "ai_deliveries/#{delivery.id}")
    expect(CrmAiDelivery.count).to eq(0)
  end

  it 'asks a failed delivery again only once and keeps it in the daily cap' do
    delivery = CrmAiDelivery.hand_out!(agent, title: 'Post', request: 'Escreva.', automatic: true)
    delivery.fail!('failed')
    same = CrmAiDelivery.find(delivery.id)

    expect(delivery.retry!).to be(true)
    expect(same.retry!).to be(false)
    expect(CrmAiDelivery.automatic_left(account)).to eq(CrmAiDelivery::MAX_AUTOMATIC_PER_DAY - 1)
  end

  it 'saves a routine switched off, runs as who saved it and refuses another account agent' do
    call(:post, 'ai_routines', params: routine_params)

    expect(response).to have_http_status(:created)
    expect(CrmAiRoutine.sole).to have_attributes(enabled: false, user_id: admin.id, agent_id: agent.id)

    call(:patch, "ai_routines/#{CrmAiRoutine.sole.id}", params: { enabled: true })
    expect(CrmAiRoutine.sole.enabled).to be(true)

    call(:post, 'ai_routines', params: routine_params.merge(agent_id: other_agent.id))
    expect(response).to have_http_status(:unprocessable_content)
    expect(CrmAiRoutine.count).to eq(1)
  end

  it 'keeps the routines of the general agent for administrators' do
    manager = create(:user, account: account, role: :agent)
    role = create(:custom_role, account: account, permissions: %w[ai_agent_manage conversation_manage])
    manager.account_users.find_by(account: account).update!(custom_role: role)

    call(:post, 'ai_routines', user: manager, params: routine_params)
    expect(response).to have_http_status(:created)

    call(:post, 'ai_routines', user: manager, params: routine_params.merge(agent_id: nil))
    expect(response).to have_http_status(:forbidden)
  end

  it 'is closed to who does not manage the AI agents' do
    call(:get, 'ai_deliveries', user: attendant)
    expect(response).to have_http_status(:unauthorized)

    call(:get, 'ai_routines', user: attendant)
    expect(response).to have_http_status(:unauthorized)
  end
end
