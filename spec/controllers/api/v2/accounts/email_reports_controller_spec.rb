require 'rails_helper'

RSpec.describe 'Api::V2::Accounts::EmailReports', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:email_inbox) { create(:channel_email, account: account).inbox }
  let(:path) { "/api/v2/accounts/#{account.id}/email_report" }

  it 'asks for a sign-in' do
    get path
    expect(response).to have_http_status(:unauthorized)
  end

  it 'is closed to agents' do
    get path, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
  end

  it 'returns the email numbers to administrators' do
    conversation = create(:conversation, account: account, inbox: email_inbox)
    create(:message, account: account, inbox: email_inbox, conversation: conversation, message_type: :incoming)

    get path, params: { days: 7, time_zone: 'America/Sao_Paulo' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    body = response.parsed_body
    expect(body['days']).to eq(7)
    expect(body['totals']['received']).to eq(1)
    expect(body['awaiting']['count']).to eq(1)
    expect(body['daily'].size).to eq(7)
  end

  it 'filters by one email inbox of the account' do
    get path, params: { inbox_id: email_inbox.id }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['by_inbox'].pluck('id')).to eq([email_inbox.id])
  end

  it 'refuses inboxes that are not email or belong to another account' do
    web_inbox = create(:inbox, account: account)
    foreign_inbox = create(:channel_email, account: create(:account)).inbox

    [web_inbox, foreign_inbox].each do |inbox|
      get path, params: { inbox_id: inbox.id }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)
    end
  end
end
