require 'rails_helper'

RSpec.describe 'CRM AI handoffs API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:member) { create(:user, account: account, role: :agent) }
  let(:outsider) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let!(:agent) do
    create(:crm_ai_agent, account: account).tap { |item| item.crm_ai_agent_inboxes.create!(inbox: inbox) }
  end
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: member, status: :open) }
  let!(:handoff) do
    create(:crm_ai_handoff, account: account, conversation: conversation, crm_ai_agent: agent, reason: 'customer_asked', summary: 'Quer humano')
  end
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_handoffs" }

  before { create(:inbox_member, inbox: inbox, user: member) }

  it 'lists paused conversations for admins and inbox members only' do
    create(:crm_ai_handoff, account: account, status: 'released')
    create(:crm_ai_handoff)

    get path, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].pluck('id')).to eq([handoff.id])
    expect(response.parsed_body['payload'].first).to include('reason' => 'customer_asked', 'conversation_id' => conversation.display_id,
                                                             'agent_name' => agent.name, 'summary' => 'Quer humano')

    get path, headers: member.create_new_auth_token
    expect(response.parsed_body['payload'].pluck('id')).to eq([handoff.id])

    get path, headers: outsider.create_new_auth_token
    expect(response.parsed_body['payload']).to be_empty
  end

  it 'gives the conversation back to the AI' do
    post "#{path}/#{handoff.id}/resolve", headers: member.create_new_auth_token

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['payload']).to include('status' => 'released', 'ai_active' => true)
    expect(handoff.reload).to have_attributes(status: 'released', released_by: member)
    expect(conversation.reload).to have_attributes(status: 'pending', assignee_id: nil)
  end

  it 'closes the alert and leaves the conversation with the team when the inbox has no AI' do
    conversation.open!
    agent.crm_ai_agent_inboxes.destroy_all

    post "#{path}/#{handoff.id}/resolve", headers: member.create_new_auth_token

    expect(response.parsed_body['payload']).to include('status' => 'released', 'ai_active' => false)
    expect(conversation.reload).to have_attributes(status: 'open', assignee_id: member.id)
  end

  it 'does not let other people or accounts release it' do
    post "#{path}/#{handoff.id}/resolve", headers: outsider.create_new_auth_token
    expect(response).to have_http_status(:not_found)

    other_account = create(:account)
    other_admin = create(:user, account: other_account, role: :administrator)
    post "/api/v1/accounts/#{other_account.id}/crm/ai_handoffs/#{handoff.id}/resolve", headers: other_admin.create_new_auth_token
    expect(response).to have_http_status(:not_found)
    expect(handoff.reload.status).to eq('open')
  end

  it 'counts open and attended alerts the person can see' do
    create(:crm_ai_handoff, account: account, conversation: create(:conversation, account: account, inbox: inbox), status: 'acknowledged')
    create(:crm_ai_handoff, account: account, status: 'open')
    create(:crm_ai_handoff, account: account, conversation: conversation, status: 'released')

    get "#{path}/summary", headers: member.create_new_auth_token
    expect(response.parsed_body).to eq('open' => 1, 'acknowledged' => 1)

    get "#{path}/summary", headers: admin.create_new_auth_token
    expect(response.parsed_body).to eq('open' => 2, 'acknowledged' => 1)

    get "#{path}/summary", headers: outsider.create_new_auth_token
    expect(response.parsed_body).to eq('open' => 0, 'acknowledged' => 0)
  end

  it 'lists the history of released handoffs on request' do
    released = create(:crm_ai_handoff, account: account, conversation: conversation, status: 'released', released_by: admin,
                                       released_at: Time.current)

    get path, params: { status: ['released'] }, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].pluck('id')).to eq([released.id])
    expect(response.parsed_body['payload'].first).to include('released_by_name' => admin.name)
  end

  describe 'POST acknowledge' do
    let(:unassigned) { create(:conversation, account: account, inbox: inbox, status: :open) }
    let!(:alert) { create(:crm_ai_handoff, account: account, conversation: unassigned, crm_ai_agent: agent) }

    it 'attends the alert and takes the conversation when nobody has it' do
      post "#{path}/#{alert.id}/acknowledge", headers: member.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['payload']).to include('status' => 'acknowledged', 'acknowledged_by_name' => member.name)
      expect(alert.reload).to have_attributes(status: 'acknowledged', acknowledged_by: member)
      expect(unassigned.reload.assignee).to eq(member)
    end

    it 'keeps the person already assigned and the first one who attended' do
      post "#{path}/#{handoff.id}/acknowledge", headers: admin.create_new_auth_token
      expect(handoff.reload).to have_attributes(status: 'acknowledged', acknowledged_by: admin)
      expect(conversation.reload.assignee).to eq(member)

      post "#{path}/#{handoff.id}/acknowledge", headers: member.create_new_auth_token
      expect(handoff.reload.acknowledged_by).to eq(admin)
    end

    it 'does not take a conversation already given back to the AI' do
      alert.update!(status: 'released', released_at: Time.current)

      post "#{path}/#{alert.id}/acknowledge", headers: member.create_new_auth_token

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_agents.errors.handoff_released'))
      expect(alert.reload).to have_attributes(status: 'released', acknowledged_by: nil)
      expect(unassigned.reload.assignee).to be_nil
    end

    it 'does not let people outside the inbox attend it' do
      post "#{path}/#{alert.id}/acknowledge", headers: outsider.create_new_auth_token

      expect(response).to have_http_status(:not_found)
      expect(alert.reload.status).to eq('open')
      expect(unassigned.reload.assignee).to be_nil
    end
  end
end
