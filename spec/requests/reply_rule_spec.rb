require 'rails_helper'

# "Só o atribuído responde": the server refuses answers and handovers that the
# reply box hides (Conversations::ReplyRule).
RSpec.describe 'Who answers the customer', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:colleague) { create(:user, account: account, role: :agent) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: nil) }
  let(:base) { "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}" }

  before { [agent, colleague, admin].each { |user| create(:inbox_member, inbox: inbox, user: user) } }

  def answer(user, headers: user.create_new_auth_token, **params)
    post "#{base}/messages", params: { content: 'oi [TESTE]' }.merge(params), headers: headers, as: :json
    response
  end

  def assign(user, assignee_id)
    post "#{base}/assignments", params: { assignee_id: assignee_id }, headers: user.create_new_auth_token, as: :json
    response
  end

  describe 'answering' do
    it 'refuses a conversation nobody took, until the person takes it' do
      expect(answer(agent)).to have_http_status(:forbidden)
      expect(response.parsed_body['reason']).to eq('unassigned')
      expect(conversation.messages.outgoing).to be_empty

      expect(assign(agent, agent.id)).to have_http_status(:success)
      expect(answer(agent)).to have_http_status(:success)
    end

    it "refuses a colleague's conversation, also to administrators" do
      conversation.update!(assignee: colleague)

      expect(answer(agent)).to have_http_status(:forbidden)
      expect(response.parsed_body).to include('reason' => 'assigned_to_other')
      expect(response.parsed_body['error']).to include(colleague.name)
      expect(answer(admin)).to have_http_status(:forbidden)
      expect(answer(colleague)).to have_http_status(:success)
    end

    it 'keeps private notes free' do
      conversation.update!(assignee: colleague)

      expect(answer(agent, private: true)).to have_http_status(:success)
      expect(conversation.messages.last).to have_attributes(private: true)
    end

    it 'lets everyone answer when the setting is off' do
      account.update!(reply_only_assignee: false)

      expect(answer(agent)).to have_http_status(:success)
    end

    it 'does not hold integrations with an administrator token, nor customer messages' do
      expect(answer(admin, headers: { api_access_token: admin.access_token.token })).to have_http_status(:success)
      expect(answer(agent, headers: { api_access_token: agent.access_token.token })).to have_http_status(:forbidden)
      # The customer's own messages are left to the message builder (API inboxes only).
      expect(answer(agent, message_type: 'incoming')).not_to have_http_status(:forbidden)
    end
  end

  # Flows, payment requests, contact info requests, location and contact
  # cards also reach the customer in the name of a person (ReplyRuleGuard).
  describe 'every other way of sending to the customer' do
    let(:channel) do
      create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
    end
    let(:inbox) { channel.inbox }
    let(:flow) { create(:whatsapp_flow, inbox: inbox, name: 'Cadastro [TESTE]') }
    let(:sends) do
      [['whatsapp_flows', { whatsapp_flow_id: flow.id, body: 'Preencha [TESTE]' }],
       ['payment_request', { amount_cents: 100, description: 'Mensalidade [TESTE]', payment_link: 'https://pagamento.example.com/teste' }],
       ['contact_info_request', {}],
       ['shared_attachment/location', { latitude: -23.5505, longitude: -46.6333 }],
       ['shared_attachment/contacts', { contact_ids: [conversation.contact_id] }]]
    end

    before do
      create(:message, account: account, inbox: inbox, conversation: conversation, sender: conversation.contact, message_type: :incoming)
    end

    def send_each(user, headers: user.create_new_auth_token)
      sends.map do |path, params|
        post "#{base}/#{path}", params: params, headers: headers, as: :json
        [path, response.status, response.parsed_body.is_a?(Hash) ? response.parsed_body['reason'] : nil]
      end
    end

    it 'refuses them all until the person takes the conversation' do
      expect(send_each(agent)).to all(satisfy { |_, status, reason| status == 403 && reason == 'unassigned' })
      conversation.update!(assignee: colleague)
      expect(send_each(admin)).to all(satisfy { |_, status, reason| status == 403 && reason == 'assigned_to_other' })
      expect(conversation.messages.outgoing).to be_empty

      conversation.update!(assignee: agent)
      expect(send_each(agent)).to all(satisfy { |_, status, _| status != 403 })
      expect(conversation.messages.outgoing).not_to be_empty
    end

    it 'does not hold an administrator token nor a setting turned off' do
      expect(send_each(admin, headers: { api_access_token: admin.access_token.token })).to all(satisfy { |_, status, _| status != 403 })

      account.update!(reply_only_assignee: false)
      expect(send_each(agent)).to all(satisfy { |_, status, _| status != 403 })
    end
  end

  describe 'passing the conversation on' do
    before { conversation.update!(assignee: colleague) }

    it 'is for the assignee and administrators' do
      expect(assign(agent, agent.id)).to have_http_status(:forbidden)
      expect(conversation.reload.assignee).to eq(colleague)

      expect(assign(colleague, agent.id)).to have_http_status(:success)
      expect(conversation.reload.assignee).to eq(agent)

      expect(assign(admin, colleague.id)).to have_http_status(:success)
      expect(conversation.reload.assignee).to eq(colleague)
    end

    it 'lets a person take it after the idle time, noted and told to the colleague' do
      account.update!(assignee_idle_minutes: 15)
      conversation.update!(waiting_since: 20.minutes.ago)

      expect(assign(agent, admin.id)).to have_http_status(:forbidden) # only for themselves
      perform_enqueued_jobs(only: Conversations::ActivityMessageJob) { expect(assign(agent, agent.id)).to have_http_status(:success) }

      expect(conversation.reload.assignee).to eq(agent)
      expect(conversation.messages.activity.pluck(:content))
        .to eq([I18n.t('conversations.activity.assignee.idle_takeover', user_name: agent.name, previous_name: colleague.name, minutes: 20)])
      expect(colleague.notifications.last).to have_attributes(notification_type: 'conversation_taken_over', secondary_actor: agent)
      expect(answer(agent)).to have_http_status(:success)
      expect(answer(colleague)).to have_http_status(:success) # goes on answering it together
    end

    it 'never leaves it with nobody, unless an administrator does it' do
      expect(assign(colleague, nil)).to have_http_status(:forbidden)
      expect(response.parsed_body['reason']).to eq('assignee_change_refused')
      expect(conversation.reload.assignee).to eq(colleague)

      expect(assign(admin, nil)).to have_http_status(:success)
      expect(conversation.reload.assignee).to be_nil
    end

    it 'waits the idle time' do
      account.update!(assignee_idle_minutes: 60)
      conversation.update!(waiting_since: 20.minutes.ago)

      expect(assign(agent, agent.id)).to have_http_status(:forbidden)
      expect(colleague.notifications).to be_empty
    end
  end

  describe 'account setting' do
    it 'is changed by administrators, with the offered idle times only' do
      patch "/api/v1/accounts/#{account.id}", params: { reply_only_assignee: false, assignee_idle_minutes: 30 },
                                              headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:success)
      expect(account.reload).to have_attributes(reply_only_assignee: false, assignee_idle_minutes: 30)

      patch "/api/v1/accounts/#{account.id}", params: { assignee_idle_minutes: 45 }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_content)
      expect(account.reload.assignee_idle_minutes).to eq(30)

      patch "/api/v1/accounts/#{account.id}", params: { reply_only_assignee: true }, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
      expect(account.reload.reply_only_assignee).to be(false)
    end
  end
end
