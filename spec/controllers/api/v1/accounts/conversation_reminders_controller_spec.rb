require 'rails_helper'

RSpec.describe 'Conversation reminders list API', type: :request do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:target) { create(:user, account: account, role: :agent) }
  let(:creator) { create(:user, account: account, role: :agent) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:path) { "/api/v1/accounts/#{account.id}/conversation_reminders" }

  before do
    create(:inbox_member, inbox: conversation.inbox, user: target)
    create(:inbox_member, inbox: conversation.inbox, user: creator)
  end

  it 'filters reminders targeted at me and created by me, pending ordered by remind_at' do
    mine = create(:conversation_reminder, conversation: conversation, target_user: target, created_by: creator,
                                          remind_at: 3.hours.from_now)
    mine_sooner = create(:conversation_reminder, conversation: conversation, target_user: target, created_by: creator,
                                                 remind_at: 1.hour.from_now)
    created_by_me = create(:conversation_reminder, conversation: conversation, target_user: creator, created_by: target,
                                                   remind_at: 2.hours.from_now)

    get path, params: { scope: 'mine', status: 'pending' }, headers: target.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.fetch('payload').pluck('id')).to eq([mine_sooner.id, mine.id])
    expect(response.parsed_body.fetch('next_page')).to be_nil

    get path, params: { scope: 'created', status: 'pending' }, headers: target.create_new_auth_token, as: :json
    expect(response.parsed_body.fetch('payload').pluck('id')).to eq([created_by_me.id])
  end

  it 'lists done and cancelled reminders latest first' do
    old = travel_to(2.hours.ago) do
      create(:conversation_reminder, conversation: conversation, target_user: target, created_by: creator,
                                     status: :done, completed_at: 1.hour.ago)
    end
    recent = create(:conversation_reminder, conversation: conversation, target_user: target, created_by: creator,
                                            status: :cancelled, cancelled_reason: 'customer_replied')
    create(:conversation_reminder, conversation: conversation, target_user: target, created_by: creator,
                                   remind_at: 5.hours.from_now)

    get path, params: { scope: 'mine', status: 'done' }, headers: target.create_new_auth_token, as: :json

    expect(response.parsed_body.fetch('payload').pluck('id')).to eq([recent.id, old.id])
    expect(response.parsed_body.fetch('payload').first).to include('status' => 'cancelled',
                                                                   'cancelled_reason' => 'customer_replied')
  end

  it 'hides reminders from conversations the user cannot see' do
    hidden_conversation = create(:conversation, account: account)
    hidden = create(:conversation_reminder, conversation: hidden_conversation, target_user: admin, created_by: target,
                                            remind_at: 2.hours.from_now)
    visible = create(:conversation_reminder, conversation: conversation, target_user: target, created_by: target)

    get path, params: { scope: 'created', status: 'pending' }, headers: target.create_new_auth_token, as: :json

    expect(response.parsed_body.fetch('payload').pluck('id')).to eq([visible.id])
    expect(response.parsed_body.fetch('payload').pluck('id')).not_to include(hidden.id)
  end

  it 'paginates 25 reminders per page with next_page' do
    Array.new(26) do |index|
      create(:conversation_reminder, conversation: conversation, target_user: target, created_by: creator,
                                     remind_at: (index + 2).hours.from_now)
    end

    get path, params: { scope: 'mine', status: 'pending', page: 1 }, headers: target.create_new_auth_token, as: :json
    expect(response.parsed_body.fetch('payload').size).to eq(25)
    expect(response.parsed_body.fetch('next_page')).to eq(2)

    get path, params: { scope: 'mine', status: 'pending', page: 2 }, headers: target.create_new_auth_token, as: :json
    expect(response.parsed_body.fetch('payload').size).to eq(1)
    expect(response.parsed_body.fetch('next_page')).to be_nil
  end

  it 'rejects an agent bot' do
    bot = create(:agent_bot, account: account)

    get path, headers: { api_access_token: bot.access_token.token }, as: :json

    expect(response).to have_http_status(:unauthorized)
  end
end
