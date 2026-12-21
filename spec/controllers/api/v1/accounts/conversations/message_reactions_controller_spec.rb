require 'rails_helper'

RSpec.describe 'Message reactions API', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:channel) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:inbox) { channel.inbox }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let!(:message) { create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, source_id: 'wamid.target') }
  let(:url) { "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/messages/#{message.id}/reaction" }

  before do
    create(:inbox_member, inbox: inbox, user: agent)
    stub_request(:post, %r{\Ahttps://graph\.facebook\.com/v24\.0/.+/messages\z})
      .to_return(status: 200, body: { messages: [{ id: 'wamid.reaction' }] }.to_json, headers: { 'Content-Type' => 'application/json' })
  end

  def headers(user = agent)
    user.create_new_auth_token
  end

  it 'adds and removes the reaction of the team' do
    post url, params: { emoji: '👍' }, headers: headers, as: :json
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq(
      'message_id' => message.id, 'conversation_id' => conversation.display_id,
      'reactions' => [{ 'side' => 'business', 'emoji' => '👍', 'user' => { 'id' => agent.id, 'name' => agent.available_name } }]
    )

    delete url, headers: headers, as: :json
    expect(response.parsed_body['reactions']).to eq([])
  end

  it 'comes with the messages of the conversation, without a query for each message' do
    create(:message_reaction, message: message, emoji: '❤️')
    get "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/messages", headers: headers, as: :json

    row = response.parsed_body['payload'].find { |item| item['id'] == message.id }
    expect(row['reactions']).to eq([{ 'side' => 'customer', 'emoji' => '❤️', 'user' => nil }])
  end

  it 'tells the screen which inboxes take reactions' do
    api_inbox = create(:inbox, account: account)
    telegram_inbox = create(:channel_telegram, account: account).inbox
    get "/api/v1/accounts/#{account.id}/inboxes", headers: headers(create(:user, account: account, role: :administrator)), as: :json

    flags = response.parsed_body['payload'].to_h { |item| [item['id'], item.values_at('supports_message_reactions', 'message_reaction_limits')] }
    expect(flags).to include(inbox.id => [true, { 'max_age_days' => 30, 'emojis' => nil }], api_inbox.id => [false, nil])
    expect(flags[telegram_inbox.id]).to match([true, { 'max_age_days' => nil, 'emojis' => include('👍', '❤️') }])
  end

  it 'answers the reason when the reaction is refused' do
    message.update!(message_type: :outgoing)
    post url, params: { emoji: '👍' }, headers: headers, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['error']).to eq(I18n.t('message_reactions.errors.not_incoming'))
  end

  it 'does not take a message of another conversation' do
    other = create(:message, account: account, message_type: :incoming)
    post url.sub("/messages/#{message.id}/", "/messages/#{other.id}/"), params: { emoji: '👍' }, headers: headers, as: :json

    expect(response).to have_http_status(:not_found)
  end

  it 'refuses who cannot open the conversation: no login, out of the inbox or by the role' do
    post url, params: { emoji: '👍' }, as: :json
    expect(response).to have_http_status(:unauthorized)

    post url, params: { emoji: '👍' }, headers: headers(create(:user, account: account, role: :agent)), as: :json
    expect(response).to have_http_status(:unauthorized)

    role = create(:custom_role, account: account, permissions: ['conversation_participating_manage'])
    agent.account_users.find_by(account: account).update!(custom_role: role)
    post url, params: { emoji: '👍' }, headers: headers, as: :json
    expect(response).to have_http_status(:unauthorized)
    expect(MessageReaction.count).to eq(0)
  end

  it 'refuses a bot' do
    bot = create(:agent_bot, account: account)
    create(:agent_bot_inbox, inbox: inbox, agent_bot: bot)
    post url, params: { emoji: '👍' }, headers: { api_access_token: bot.access_token.token }, as: :json

    expect(response).to have_http_status(:unauthorized)
  end
end
