require 'rails_helper'

RSpec.describe 'Inbox chatbots API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:member) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:other_account) { create(:account) }
  let(:flow) { { 'triggers' => [{ 'type' => 'any_message' }], 'start' => 'b1', 'blocks' => [{ 'id' => 'b1', 'type' => 'message', 'text' => 'Oi' }] } }
  let!(:welcome) { create(:crm_chatbot, account: account, name: 'Boas-vindas', flow: flow) }
  let(:url) { "/api/v1/accounts/#{account.id}/inboxes/#{inbox.id}/chatbots" }

  def change(user: admin, to: url, **params)
    patch to, params: params, headers: user.create_new_auth_token, as: :json
  end

  def linked_ids
    CrmChatbotInbox.where(inbox_id: inbox.id).order(:chatbot_id).pluck(:chatbot_id)
  end

  def payload
    response.parsed_body['payload']
  end

  it 'shows the chatbots of this inbox and the ones of the account' do
    create(:crm_chatbot, account: other_account)
    draft = create(:crm_chatbot, account: account, name: 'Atendimento', enabled: false, description: 'Horários')
    draft.chatbot_inboxes.create!(inbox: inbox)

    get url, headers: admin.create_new_auth_token

    expect(payload).to eq(
      'chatbot_ids' => [draft.id],
      'chatbots' => [{ 'id' => draft.id, 'name' => 'Atendimento', 'description' => 'Horários', 'enabled' => false, 'published' => false },
                     { 'id' => welcome.id, 'name' => 'Boas-vindas', 'description' => nil, 'enabled' => true, 'published' => true }]
    )
  end

  it 'takes the place of the chatbots linked before' do
    other = create(:crm_chatbot, account: account)

    change(chatbot_ids: [welcome.id, other.id])
    expect([payload['chatbot_ids'], linked_ids]).to eq([[welcome.id, other.id].sort] * 2)
    expect(inbox.reload.automation_mode).to eq('chatbot')

    change(chatbot_ids: [other.id])
    expect(linked_ids).to eq([other.id])

    change(chatbot_ids: [])
    expect(linked_ids).to be_empty
    expect(inbox.reload.automation_mode).to be_nil
  end

  it 'shares the inbox with an internal AI agent' do
    create(:crm_ai_agent, account: account).crm_ai_agent_inboxes.create!(inbox: inbox)

    change(chatbot_ids: [welcome.id])

    expect(response).to have_http_status(:ok)
    expect(inbox.reload.automation_mode).to eq('chatbot_and_ai')
  end

  it 'refuses an inbox that uses an external bot' do
    AgentBotInbox.create!(inbox: inbox, agent_bot: create(:agent_bot, account: account))

    change(chatbot_ids: [welcome.id])

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['message']).to include('Agent Bot')
    expect(linked_ids).to be_empty
  end

  it 'changes nothing when a chatbot is not of this account or the list is not valid' do
    welcome.chatbot_inboxes.create!(inbox: inbox)
    foreign = create(:crm_chatbot, account: other_account)

    [[foreign.id], [welcome.id, 0], 'x', [[1]], { id: 1 }, nil].each do |ids|
      change(chatbot_ids: ids)
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_chatbots.errors.chatbot_gone'))
    end
    change
    expect(response).to have_http_status(:unprocessable_entity)
    expect(linked_ids).to eq([welcome.id])
  end

  it 'keeps in the audit log who linked and removed the chatbot' do
    change(chatbot_ids: [welcome.id])
    change(chatbot_ids: [])

    audits = account.associated_audits.where(auditable_type: 'CrmChatbotInbox').order(:id)
    expect(audits.map { |audit| [audit.action, audit.user_id] }).to eq([['create', admin.id], ['destroy', admin.id]])
  end

  it 'keeps accounts apart and is only for administrators' do
    create(:inbox_member, user: member, inbox: inbox)
    change(user: member, chatbot_ids: [welcome.id])
    expect(response).to have_http_status(:unauthorized)

    other_admin = create(:user, account: other_account, role: :administrator)
    change(user: other_admin, to: "/api/v1/accounts/#{other_account.id}/inboxes/#{inbox.id}/chatbots", chatbot_ids: [])
    expect(response).to have_http_status(:not_found)
    expect(linked_ids).to be_empty
  end

  it 'is closed while the module is off in the account' do
    account.disable_features!('chatbots')

    change(chatbot_ids: [welcome.id])

    expect(response).not_to have_http_status(:ok)
    expect(linked_ids).to be_empty
  end
end
