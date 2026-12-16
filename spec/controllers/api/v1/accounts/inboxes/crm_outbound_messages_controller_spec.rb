require 'rails_helper'

RSpec.describe 'Inbox CRM outbound messages API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:url) { "/api/v1/accounts/#{account.id}/inboxes/#{inbox.id}/crm_outbound_messages" }

  it 'lists the newest bubbles of the inbox first' do
    old = create(:crm_outbound_message, conversation: conversation, created_at: 2.hours.ago, status: :sent, sent_at: 2.hours.ago)
    new_row = create(:crm_outbound_message, conversation: conversation, content: 'Novo', source_type: 'followup', source_id: 4)
    create(:crm_outbound_message)

    get url, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['payload'].pluck('id')).to eq([new_row.id, old.id])
    expect(response.parsed_body['payload'].first).to include(
      'status' => 'queued', 'content' => 'Novo', 'source_type' => 'followup', 'source_id' => 4,
      'conversation_id' => conversation.display_id, 'bubble_index' => 0, 'error_code' => nil
    )
    expect(response.parsed_body['meta']).to eq('current_page' => 1, 'next_page' => nil)
  end

  it 'filters by status and ignores unknown statuses' do
    create(:crm_outbound_message, conversation: conversation)
    failed = create(:crm_outbound_message, conversation: conversation, status: :failed, error_code: 'message_invalid')

    get url, params: { status: 'failed' }, headers: admin.create_new_auth_token

    expect(response.parsed_body['payload'].pluck('id')).to eq([failed.id])

    get url, params: { status: 'whatever' }, headers: admin.create_new_auth_token

    expect(response.parsed_body['payload'].size).to eq(2)
  end

  it 'pages 50 at a time' do
    create_list(:crm_outbound_message, 51, conversation: conversation)

    get url, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['payload'].size).to eq(50)
    expect(response.parsed_body['meta']['next_page']).to eq(2)

    get url, params: { page: 2 }, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].size).to eq(1)
    expect(response.parsed_body['meta']['next_page']).to be_nil
  end

  it 'is only for administrators of the account' do
    create(:inbox_member, user: agent, inbox: inbox)

    get url, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)

    get "/api/v1/accounts/#{account.id}/inboxes/#{create(:inbox).id}/crm_outbound_messages", headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
  end
end
