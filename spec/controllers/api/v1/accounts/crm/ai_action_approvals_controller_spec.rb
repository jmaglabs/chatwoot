require 'rails_helper'

RSpec.describe 'CRM AI action approvals API', type: :request do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent_user) { create(:user, account: account, role: :agent) }
  let(:conversation) { create(:conversation, account: account) }
  let(:tool) { create(:crm_ai_tool, :action, account: account, name: 'Cancelar pedido') }
  let(:agent) { create(:crm_ai_agent, account: account, name: 'Luna', tool_choices: [{ tool_id: tool.id, mode: 'action' }]) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_action_approvals" }
  let!(:approval) { ask }

  def ask(in_conversation: conversation, **values)
    CrmAiActionApproval.create!(account: in_conversation.account, crm_ai_agent: agent, conversation: in_conversation, crm_ai_tool: tool,
                                label: 'Cancelar pedido', arguments: { 'order_id' => 'A1' }, **values)
  end

  it 'lists only what still waits in the account', :aggregate_failures do
    ask(created_at: 3.days.ago)
    ask(status: 'refused')
    ask(in_conversation: create(:conversation))

    get path, headers: admin.create_new_auth_token

    expect(response.parsed_body['meta']).to eq('count' => 1)
    expect(response.parsed_body['payload'].sole).to include('id' => approval.id, 'label' => 'Cancelar pedido', 'agent_name' => 'Luna',
                                                            'arguments' => { 'order_id' => 'A1' }, 'status' => 'pending',
                                                            'conversation_display_id' => conversation.display_id)
  end

  it 'refuses the action and answers 422 to a second decision', :aggregate_failures do
    post "#{path}/#{approval.id}/reject", headers: admin.create_new_auth_token

    expect(response.parsed_body['payload']).to include('status' => 'refused')
    post "#{path}/#{approval.id}/approve", headers: admin.create_new_auth_token
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_agents.errors.approval_decided'))
  end

  it 'is only for who manages the AI agents, and only inside the account', :aggregate_failures do
    get path, headers: agent_user.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)
    post "#{path}/#{approval.id}/approve", headers: agent_user.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)

    outsider = create(:user, account: create(:account), role: :administrator)
    post "/api/v1/accounts/#{outsider.accounts.first.id}/crm/ai_action_approvals/#{approval.id}/reject",
         headers: outsider.create_new_auth_token
    expect(response).to have_http_status(:not_found)
    expect(approval.reload.status).to eq('pending')
  end
end
