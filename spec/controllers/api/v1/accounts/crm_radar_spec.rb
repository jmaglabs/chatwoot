require 'rails_helper'

# The radar endpoint now feeds the "Atrasadas" tab of Atendimento; its rules
# stay the same as the old Radar de respostas page.
RSpec.describe 'CRM response radar', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:url) { "/api/v1/accounts/#{account.id}/crm_radar" }

  it 'returns overdue conversations in the inboxes the agent can access' do
    oldest = create(:conversation, account: account)
    create(:inbox_member, inbox: oldest.inbox, user: agent)
    overdue = create(:conversation, account: account, inbox: oldest.inbox, status: :pending, assignee: agent)
    fresh = create(:conversation, account: account, inbox: oldest.inbox)
    hidden = create(:conversation, account: account)
    create(:message, conversation: overdue, account: account, inbox: overdue.inbox, message_type: :outgoing, sender: agent, content: 'Vou ver')
    [oldest, overdue, fresh, hidden].zip([35, 28, 2, 40]).each do |conversation, hours|
      conversation.update!(waiting_since: hours.hours.ago)
    end

    get url, params: { hours: 24 }, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    payload = response.parsed_body.fetch('payload')
    expect(payload.pluck('id')).to eq([oldest.display_id, overdue.display_id])
    expect(payload.first).to include('inbox_id' => oldest.inbox_id, 'assignee_id' => nil)
    expect(payload.second).to include('assignee_id' => agent.id, 'assignee_name' => agent.name, 'inbox_name' => oldest.inbox.name)
    # The same "quem atende" fields as the other Atendimento tabs.
    expect(payload.second['last_agent_message']).to include('content' => 'Vou ver', 'sender_name' => agent.name)
    expect(payload.second).to include('assigned_by_name' => nil, 'last_customer_message' => nil)
  end

  it 'shows administrators every inbox and honours the 4 h choice' do
    admin = create(:user, account: account, role: :administrator)
    recent = create(:conversation, account: account)
    recent.update!(waiting_since: 5.hours.ago)

    get url, params: { hours: 4 }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body.fetch('payload').pluck('id')).to eq([recent.display_id])

    get url, params: { hours: 24 }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body.fetch('payload')).to be_empty
  end

  it 'searches like the other tabs of Atendimento' do
    admin = create(:user, account: account, role: :administrator)
    contact = create(:contact, account: account, name: '[TESTE] Cliente Atrasado')
    late = create(:conversation, account: account, contact: contact)
    other = create(:conversation, account: account)
    [late, other].each { |conversation| conversation.update!(waiting_since: 30.hours.ago) }

    get url, params: { hours: 24, q: 'atrasado' }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body.fetch('payload').pluck('id')).to eq([late.display_id])
  end

  it 'never lists an email conversation, for administrators and agents' do
    admin = create(:user, account: account, role: :administrator)
    email_inbox = create(:channel_email, account: account).inbox
    late = create(:conversation, account: account)
    mail = create(:conversation, account: account, inbox: email_inbox)
    [late, mail].each do |conversation|
      create(:inbox_member, inbox: conversation.inbox, user: agent)
      conversation.update!(waiting_since: 30.hours.ago)
    end

    [admin, agent].each do |user|
      get url, params: { hours: 24 }, headers: user.create_new_auth_token, as: :json
      expect(response.parsed_body.fetch('payload').pluck('id')).to eq([late.display_id])
    end
  end

  # A phone conversation waits since its first call, even after the call is
  # deleted; what is left to do about calls is in Ligações.
  describe 'with a phone inbox' do
    include_context 'with Twilio voice encryption'

    it 'never lists the conversation of a phone call' do
      admin = create(:user, account: account, role: :administrator)
      phone_inbox = create(:channel_twilio_voice, account: account).inbox
      late = create(:conversation, account: account)
      call = create(:conversation, account: account, inbox: phone_inbox)
      [late, call].each { |conversation| conversation.update!(waiting_since: 30.hours.ago) }

      get url, params: { hours: 24 }, headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body.fetch('payload').pluck('id')).to eq([late.display_id])
    end
  end

  it 'refuses visitors and people of another account' do
    create(:conversation, account: account).update!(waiting_since: 30.hours.ago)
    stranger = create(:user, account: create(:account), role: :administrator)

    get url, as: :json
    expect(response).to have_http_status(:unauthorized)

    get url, headers: stranger.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
  end

  # The dashboard sends /crm/radar to /crm/attendance?tab=late; the server
  # must keep serving the app at the old address for saved links.
  it 'still serves the dashboard at the old radar address' do
    get "/app/accounts/#{account.id}/crm/radar"

    expect(response).to have_http_status(:success)
  end
end
