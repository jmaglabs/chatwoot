require 'rails_helper'

RSpec.describe 'Message details API', type: :request do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:outsider) { create(:user, account: account, role: :agent) }
  let(:message) { create(:message, account: account, inbox: conversation.inbox, conversation: conversation, message_type: :outgoing, sender: agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/messages/#{message.id}/details" }

  before { create(:inbox_member, inbox: conversation.inbox, user: agent) }

  it 'returns the details to an agent of the inbox' do
    get path, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include('id' => message.id, 'conversation_id' => conversation.display_id)
    expect(response.parsed_body['author']).to include('kind' => 'agent', 'name' => agent.available_name)
  end

  it 'returns the details to administrators' do
    get path, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
  end

  it 'hides everything from agents who cannot see the conversation' do
    get path, headers: outsider.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unauthorized)
    expect(response.parsed_body).not_to include('id')
  end

  it 'rejects people from another account' do
    stranger = create(:user, account: create(:account), role: :administrator)

    get path, headers: stranger.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unauthorized)
  end

  it 'does not find a message of another conversation' do
    other_conversation = create(:conversation, account: account, inbox: conversation.inbox)
    other = create(:message, account: account, inbox: conversation.inbox, conversation: other_conversation)

    get path.sub("messages/#{message.id}", "messages/#{other.id}"), headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:not_found)
  end

  it 'does not open activity messages' do
    activity = create(:message, account: account, inbox: conversation.inbox, conversation: conversation, message_type: :activity)

    get path.sub("messages/#{message.id}", "messages/#{activity.id}"), headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:not_found)
  end

  it 'refuses agent bot tokens' do
    bot = create(:agent_bot, account: account)
    create(:agent_bot_inbox, agent_bot: bot, inbox: conversation.inbox)

    get path, headers: { api_access_token: bot.access_token.token }, as: :json

    expect(response).to have_http_status(:unauthorized)
  end
end
