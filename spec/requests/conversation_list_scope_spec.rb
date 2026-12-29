require 'rails_helper'

RSpec.describe 'Conversation list scope', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:email_inbox) { create(:channel_email, account: account).inbox }
  let(:path) { "/api/v1/accounts/#{account.id}/conversations" }
  let(:headers) { agent.create_new_auth_token }

  before do
    create(:inbox_member, user: agent, inbox: inbox)
    create(:inbox_member, user: agent, inbox: email_inbox)
  end

  it 'applies channel scope to the list, counts, and advanced filters' do
    chat = create(:conversation, account: account, inbox: inbox)
    mail = create(:conversation, account: account, inbox: email_inbox)
    create(:conversation, account: account, inbox: create(:channel_email, account: account).inbox)

    get path, params: { channel_scope: 'non_email' }, headers: headers.dup, as: :json
    expect(response.parsed_body.dig('data', 'payload').pluck('id')).to eq([chat.display_id])

    get "#{path}/meta", params: { channel_scope: 'email' }, headers: headers.dup, as: :json
    expect(response.parsed_body.dig('meta', 'all_count')).to eq(1)

    post "#{path}/filter", params: { channel_scope: 'email', payload: [] }, headers: headers.dup, as: :json
    expect(response.parsed_body['payload'].pluck('id')).to eq([mail.display_id])
  end

  it 'uses incoming messages after the last read time before counting or paginating' do
    unread = create(:conversation, account: account, inbox: email_inbox)
    read = create(:conversation, account: account, inbox: email_inbox, agent_last_seen_at: 1.minute.ago)
    outgoing_only = create(:conversation, account: account, inbox: email_inbox)
    create(:message, conversation: unread, inbox: email_inbox, account: account, message_type: :incoming)
    create(:message, conversation: read, inbox: email_inbox, account: account, message_type: :incoming, created_at: 1.hour.ago)
    create(:message, conversation: outgoing_only, inbox: email_inbox, account: account, message_type: :outgoing)
    params = { channel_scope: 'email', unread_only: true }

    get path, params: params, headers: headers.dup, as: :json
    expect(response.parsed_body.dig('data', 'payload').pluck('id')).to eq([unread.display_id])
    expect(response.parsed_body.dig('data', 'meta', 'all_count')).to eq(1)

    unread.update!(agent_last_seen_at: Time.current)
    post "#{path}/filter", params: params.merge(payload: []), headers: headers.dup, as: :json
    expect(response.parsed_body['payload']).to be_empty
  end

  it 'leaves email conversations out of every conversation list by default' do
    chat = create(:conversation, account: account, inbox: inbox, status: :open)
    mail = create(:conversation, account: account, inbox: email_inbox, status: :open)
    [chat, mail].each do |conversation|
      create(:conversation_participant, conversation: conversation, user: agent, account: account)
      create(:mention, conversation: conversation, user: agent, account: account)
      create(:message, conversation: conversation, account: account, message_type: :incoming)
    end

    %w[participating mention unattended].each do |conversation_type|
      get path, params: { conversation_type: conversation_type }, headers: headers.dup, as: :json
      expect(response.parsed_body.dig('data', 'payload').pluck('id')).to eq([chat.display_id]), conversation_type
    end

    get path, params: { inbox_id: email_inbox.id }, headers: headers.dup, as: :json
    expect(response.parsed_body.dig('data', 'payload')).to be_empty

    get "#{path}/meta", headers: headers.dup, as: :json
    expect(response.parsed_body.dig('meta', 'all_count')).to eq(1)

    post "#{path}/filter", params: { payload: [] }, headers: headers.dup, as: :json
    expect(response.parsed_body['payload'].pluck('id')).to eq([chat.display_id])
  end

  context 'with a phone inbox' do
    include_context 'with Twilio voice encryption'

    let(:phone_inbox) { create(:channel_twilio_voice, account: account).inbox }

    before { create(:inbox_member, user: agent, inbox: phone_inbox) }

    it 'leaves the conversations of calls out of every list but still opens them by id' do
      chat = create(:conversation, account: account, inbox: inbox, status: :open, assignee: agent)
      phone = create(:conversation, account: account, inbox: phone_inbox, status: :open, assignee: agent)
      [chat, phone].each do |conversation|
        create(:conversation_participant, conversation: conversation, user: agent, account: account)
        create(:mention, conversation: conversation, user: agent, account: account)
        conversation.update!(label_list: 'vip')
        create(:message, conversation: conversation, account: account, message_type: :incoming)
      end

      [{}, { conversation_type: 'participating' }, { conversation_type: 'mention' }, { conversation_type: 'unattended' },
       { labels: ['vip'] }, { channel_scope: 'non_email' }].each do |params|
        get path, params: params, headers: headers.dup, as: :json
        expect(response.parsed_body.dig('data', 'payload').pluck('id')).to eq([chat.display_id]), params.to_s
        expect(response.parsed_body.dig('data', 'meta', 'all_count')).to eq(1), params.to_s
      end

      [{ inbox_id: phone_inbox.id }, { channel_scope: 'email' }].each do |params|
        get path, params: params, headers: headers.dup, as: :json
        expect(response.parsed_body.dig('data', 'payload')).to be_empty, params.to_s
      end

      post "#{path}/filter", params: { payload: [] }, headers: headers.dup, as: :json
      expect(response.parsed_body['payload'].pluck('id')).to eq([chat.display_id])

      get "#{path}/#{phone.display_id}", headers: headers.dup, as: :json
      expect(response).to have_http_status(:success)
      expect(response.parsed_body['id']).to eq(phone.display_id)
    end
  end

  it 'returns a validation error for an unknown scope' do
    get path, params: { channel_scope: 'unknown' }, headers: headers.dup, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
  end
end
