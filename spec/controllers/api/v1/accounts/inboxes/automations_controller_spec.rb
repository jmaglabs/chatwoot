require 'rails_helper'

RSpec.describe 'Inbox automation API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:member) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:agent) { create(:crm_ai_agent, account: account) }
  let(:url) { "/api/v1/accounts/#{account.id}/inboxes/#{inbox.id}/automation" }

  before do
    create(:inbox_member, user: member, inbox: inbox)
    agent.crm_ai_agent_inboxes.create!(inbox: inbox)
  end

  it 'turns off everything that answers on its own in the inbox' do
    delete url, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(inbox.reload.automation_mode).to be_nil
    expect(CrmAiAgent.exists?(agent.id)).to be(true)
  end

  it 'is fine when nothing was connected' do
    agent.crm_ai_agent_inboxes.destroy_all

    delete url, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
  end

  it 'is only for administrators of the account' do
    delete url, headers: member.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)

    other_account = create(:account)
    other_admin = create(:user, account: other_account, role: :administrator)
    delete "/api/v1/accounts/#{other_account.id}/inboxes/#{inbox.id}/automation", headers: other_admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)

    expect(inbox.reload.automation_mode).to eq('crm_ai_agents')
  end
end
