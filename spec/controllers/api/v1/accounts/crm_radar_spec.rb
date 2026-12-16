require 'rails_helper'

RSpec.describe 'CRM response radar', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }

  it 'returns overdue conversations in the inboxes the agent can access' do
    oldest = create(:conversation, account: account)
    create(:inbox_member, inbox: oldest.inbox, user: agent)
    overdue = create(:conversation, account: account, inbox: oldest.inbox, status: :pending)
    fresh = create(:conversation, account: account, inbox: oldest.inbox)
    hidden = create(:conversation, account: account)
    [oldest, overdue, fresh, hidden].zip([35, 28, 2, 40]).each do |conversation, hours|
      conversation.update!(waiting_since: hours.hours.ago)
    end

    get "/api/v1/accounts/#{account.id}/crm_radar", params: { hours: 24 }, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.fetch('payload').pluck('id')).to eq([oldest.display_id, overdue.display_id])
    expect(response.parsed_body.fetch('payload').first).to include('inbox_id' => oldest.inbox_id)
  end
end
