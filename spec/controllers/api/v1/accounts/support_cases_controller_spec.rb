require 'rails_helper'

RSpec.describe 'Support cases API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:conversation) { create(:conversation, account: account) }
  let(:path) { "/api/v1/accounts/#{account.id}/support_cases" }

  it 'opens a case on a conversation and records the staff response' do
    headers = admin.create_new_auth_token
    post path, params: { support_case: { conversation_id: conversation.display_id, title: 'Verify delivery', details: 'Confirm the handover' } },
               headers: headers, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include('title' => 'Verify delivery', 'conversation_id' => conversation.display_id)
    case_id = response.parsed_body.fetch('id')

    post "#{path}/#{case_id}/resolve", params: { resolution: 'The parcel was delivered.' }, headers: headers, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include('resolution' => 'The parcel was delivered.')
    expect(SupportCase.find(case_id).resolved_by).to eq(admin)
    expect(conversation.reload).to be_open

    get path, params: { status: 'resolved' }, headers: headers, as: :json

    expect(response.parsed_body.fetch('payload').pluck('id')).to eq([case_id])
  end

  it 'does not allow a resolved case to overwrite the original response' do
    item = SupportCase.create!(conversation: conversation, title: 'Verify delivery', details: 'Confirm the handover')
    item.resolve!(resolution: 'Original', user: admin)

    post "#{path}/#{item.id}/resolve", params: { resolution: 'Replacement' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(item.reload.resolution).to eq('Original')
  end

  it 'lists cases only for inboxes the agent can access' do
    create(:inbox_member, inbox: conversation.inbox, user: agent)
    visible = SupportCase.create!(conversation: conversation, title: 'Visible', details: 'Confirm delivery')
    hidden = SupportCase.create!(conversation: create(:conversation, account: account), title: 'Hidden', details: 'Confirm location')
    headers = agent.create_new_auth_token

    get path, headers: headers, as: :json
    expect(response.parsed_body.fetch('payload').pluck('id')).to eq([visible.id])

    get "#{path}/#{hidden.id}", headers: headers, as: :json
    expect(response).to have_http_status(:not_found)
  end

  it 'does not expose a case from another account to this account administrator' do
    item = SupportCase.create!(conversation: create(:conversation), title: 'Other account', details: 'Confirm delivery')

    get "#{path}/#{item.id}", headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:not_found)
  end
end
