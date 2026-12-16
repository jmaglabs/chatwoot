require 'rails_helper'

RSpec.describe 'CRM AI handoffs API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:member) { create(:user, account: account, role: :agent) }
  let(:outsider) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let!(:agent) do
    create(:crm_ai_agent, :enabled, account: account).tap { |item| item.crm_ai_agent_inboxes.create!(inbox: inbox) }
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
    expect(response.parsed_body['payload']['status']).to eq('released')
    expect(handoff.reload).to have_attributes(status: 'released', released_by: member)
    expect(conversation.reload).to have_attributes(status: 'pending', assignee_id: nil)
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
end
