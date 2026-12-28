require 'rails_helper'

RSpec.describe 'Support cases API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:conversation) { create(:conversation, account: account) }
  let(:path) { "/api/v1/accounts/#{account.id}/support_cases" }

  def ai_case(title = 'Verify delivery', on: conversation)
    SupportCase.create!(conversation: on, title: title, details: 'Confirm the handover')
  end

  describe 'opening a case' do
    it 'refuses a person with 403: only the AI agent opens cases' do
      [admin, agent].each do |user|
        post path, params: { support_case: { conversation_id: conversation.display_id, title: 'By hand', details: 'Typed by a person' } },
                   headers: user.create_new_auth_token, as: :json

        expect(response).to have_http_status(:forbidden)
      end
      expect(SupportCase.count).to eq(0)
    end

    it 'explains the refusal in the language of the account' do
      account.update!(locale: 'pt_BR')
      post path, params: { support_case: { conversation_id: conversation.display_id, title: 'À mão' } },
                 headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body['message']).to eq('Só o agente de IA abre casos. Para pedir ajuda da equipe, use um alerta.')
    end

    it 'still lets the internal AI agent open one through its capability' do
      ai_agent = create(:crm_ai_agent, account: account, capabilities: %w[handoff open_case])
      actions = Crm::AiAgents::Actions.new(agent: ai_agent, conversation: conversation)

      expect do
        actions.apply([{ id: 'c-1', name: 'open_case', arguments: { 'title' => 'Check the invoice', 'details' => 'The customer asked for a copy' } }])
      end.to change(SupportCase, :count).by(1)
      expect(SupportCase.last).to have_attributes(opened_by: nil, status: 'open')
    end
  end

  describe 'answering a case' do
    let(:item) { ai_case }

    before do
      create(:crm_ai_agent, account: account, name: 'Luna').crm_ai_agent_inboxes.create!(inbox: conversation.inbox)
      conversation.update!(assignee: nil)
      create(:inbox_member, user: agent, inbox: conversation.inbox)
      create(:message, account: account, inbox: conversation.inbox, conversation: conversation, message_type: :incoming, content: 'Oi')
    end

    it 'accepts one click once and shows the history with the delivery status' do
      2.times do
        post "#{path}/#{item.id}/reply", params: { outcome: 'done', content: 'It leaves today', request_token: 'abc' },
                                         headers: agent.create_new_auth_token, as: :json
        expect(response).to have_http_status(:ok)
      end

      body = response.parsed_body
      expect(body).to include('waiting_on' => 'delivery', 'can_retry' => false, 'status' => 'acknowledged')
      expect(body['events'].pluck('kind', 'delivery_status', 'user_name')).to eq([['done', 'pending', agent.name]])
    end

    it 'keeps an answer given as guidance for the AI, once, and can suggest it for the knowledge base' do
      2.times do
        post "#{path}/#{item.id}/reply", params: { outcome: 'done', content: 'Sai hoje, prazo de 2 dias.', request_token: 'g-1',
                                                   guidance: true, save_to_knowledge: true },
                                         headers: agent.create_new_auth_token, as: :json
        expect(response).to have_http_status(:ok)
      end

      notes = Crm::AiAgents::Guidance.notes(conversation)
      expect(notes.count).to eq(1)
      expect(notes.first).to have_attributes(sender: agent)
      expect(Crm::AiAgents::Guidance.texts(conversation)).to eq(['Sai hoje, prazo de 2 dias.'])
      expect(CrmKnowledgeSuggestion.where(source_conversation: conversation).count).to eq(1)
      expect(response.parsed_body['events'].pluck('kind', 'delivery_status')).to eq([%w[done pending]])
    end

    it 'refuses a guidance shorter than 5 characters and keeps the case open' do
      post "#{path}/#{item.id}/reply", params: { outcome: 'done', content: ' ok ', request_token: 'g-2', guidance: true },
                                       headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('code' => 'content_short', 'message' => include('5'))
      expect(item.reload.resolved_at).to be_nil
      expect(Crm::AiAgents::Guidance.notes(conversation)).to be_empty
    end

    it 'does not keep guidance for an answer that is not done, nor without asking' do
      post "#{path}/#{item.id}/reply", params: { outcome: 'done', content: 'Sai hoje' }, headers: agent.create_new_auth_token, as: :json
      expect(response.parsed_body).not_to have_key('guidance')
      expect(Crm::AiAgents::Guidance.notes(conversation)).to be_empty
    end

    it 'says why the customer cannot be told, before and after trying' do
      conversation.update!(assignee: admin)

      get "#{path}/#{item.id}", headers: agent.create_new_auth_token
      expect(response.parsed_body['delivery_block']).to include('code' => 'human_took_over', 'message' => be_present)

      post "#{path}/#{item.id}/reply", params: { outcome: 'done', content: 'It leaves today' }, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('code' => 'human_took_over', 'message' => be_present)
    end

    it 'tries again and stops waiting for the customer' do
      item.events.create!(kind: 'done', content: 'It leaves today', delivery_status: 'not_sent', delivery_reason: 'ai_unavailable')
      item.update!(attention: 'not_sent')
      post "#{path}/#{item.id}/retry_reply", headers: agent.create_new_auth_token, as: :json
      expect(response.parsed_body).to include('waiting_on' => 'delivery', 'attention' => nil)

      item.update!(waiting_on: 'customer')
      post "#{path}/#{item.id}/stop_waiting", headers: agent.create_new_auth_token, as: :json
      expect(response.parsed_body).to include('waiting_on' => nil)
    end

    it 'is closed to people outside the inbox and to other accounts' do
      outsider = create(:user, account: account, role: :agent)
      stranger = create(:user, account: create(:account), role: :administrator)
      [outsider, stranger].each do |user|
        post "#{path}/#{item.id}/reply", params: { outcome: 'close', content: 'x' }, headers: user.create_new_auth_token, as: :json
        expect(response.status).to be_in([401, 403, 404])
      end
      expect(item.events).to be_empty
    end
  end

  it 'takes a new case and moves it from Novos to Atendendo' do
    item = ai_case
    headers = admin.create_new_auth_token

    get path, params: { status: ['open'] }, headers: headers
    expect(response.parsed_body.fetch('payload').pluck('id', 'status')).to eq([[item.id, 'open']])
    expect(response.parsed_body.fetch('payload').first['pending_question']).to eq('Verify delivery')

    post "#{path}/#{item.id}/acknowledge", headers: headers, as: :json
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include('status' => 'acknowledged', 'acknowledged_by_name' => admin.name)

    get "#{path}/summary", headers: headers, as: :json
    expect(response.parsed_body).to eq('open' => 0, 'acknowledged' => 1)
  end

  it 'resolves a taken case and moves it to Histórico' do
    item = ai_case
    item.acknowledge!(admin)
    headers = admin.create_new_auth_token

    post "#{path}/#{item.id}/resolve", params: { resolution: 'The parcel was delivered.' }, headers: headers, as: :json
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include('status' => 'resolved', 'resolution' => 'The parcel was delivered.')
    expect(item.reload.resolved_by).to eq(admin)
    expect(conversation.reload).to be_open

    get path, params: { status: ['resolved'] }, headers: headers
    expect(response.parsed_body.fetch('payload').pluck('id')).to eq([item.id])
  end

  it 'keeps the first person who took the case' do
    item = ai_case
    item.acknowledge!(agent)

    post "#{path}/#{item.id}/acknowledge", headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(item.reload.acknowledged_by).to eq(agent)
  end

  it 'lists cases opened by hand before this change as new' do
    old = ai_case('Old one')
    old.update_columns(opened_by_id: admin.id, created_at: 2.days.ago) # rubocop:disable Rails/SkipsModelValidations

    get path, params: { status: ['open'] }, headers: admin.create_new_auth_token

    expect(response.parsed_body.fetch('payload').pluck('id')).to eq([old.id])
  end

  it 'does not allow a resolved case to overwrite the original response' do
    item = ai_case
    item.resolve!(resolution: 'Original', user: admin)

    post "#{path}/#{item.id}/resolve", params: { resolution: 'Replacement' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(item.reload.resolution).to eq('Original')
  end

  it 'lists and counts cases only for inboxes the agent can access' do
    create(:inbox_member, inbox: conversation.inbox, user: agent)
    visible = ai_case('Visible')
    hidden = ai_case('Hidden', on: create(:conversation, account: account))
    headers = agent.create_new_auth_token

    get path, headers: headers, as: :json
    expect(response.parsed_body.fetch('payload').pluck('id')).to eq([visible.id])

    get "#{path}/summary", headers: headers, as: :json
    expect(response.parsed_body).to eq('open' => 1, 'acknowledged' => 0)

    get "#{path}/#{hidden.id}", headers: headers, as: :json
    expect(response).to have_http_status(:not_found)

    post "#{path}/#{hidden.id}/acknowledge", headers: headers, as: :json
    expect(response).to have_http_status(:not_found)
    expect(hidden.reload.acknowledged_at).to be_nil
  end

  it 'counts no email conversation, and still opens its case' do
    email_inbox = create(:channel_email, account: account).inbox
    [conversation.inbox, email_inbox].each { |inbox| create(:inbox_member, inbox: inbox, user: agent) }
    ai_case('Chat')
    mail_case = ai_case('Mail', on: create(:conversation, account: account, inbox: email_inbox))

    [admin, agent].each do |user|
      get "#{path}/summary", headers: user.create_new_auth_token, as: :json
      expect(response.parsed_body).to eq('open' => 1, 'acknowledged' => 0)

      get "#{path}/#{mail_case.id}", headers: user.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
    end
  end

  it 'keeps accounts apart' do
    item = ai_case('Other account', on: create(:conversation))
    headers = admin.create_new_auth_token

    get "#{path}/#{item.id}", headers: headers, as: :json
    expect(response).to have_http_status(:not_found)

    post "#{path}/#{item.id}/acknowledge", headers: headers, as: :json
    expect(response).to have_http_status(:not_found)

    get "#{path}/summary", headers: headers, as: :json
    expect(response.parsed_body).to eq('open' => 0, 'acknowledged' => 0)
  end
end
