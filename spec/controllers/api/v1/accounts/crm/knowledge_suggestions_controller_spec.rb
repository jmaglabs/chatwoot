require 'rails_helper'

RSpec.describe 'CRM self-learning queue API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent_user) { create(:user, account: account, role: :agent) }
  let(:conversation) { create(:conversation, account: account) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/knowledge_suggestions" }
  let!(:suggestion) do
    create(:crm_knowledge_suggestion, account: account, title: 'Trocas', content: 'Até 30 dias.', source_conversation: conversation)
  end

  it 'lists the queue with the source conversation' do
    get path, headers: admin.create_new_auth_token

    expect(response.parsed_body['payload'].first).to include('id' => suggestion.id, 'title' => 'Trocas',
                                                             'conversation_display_id' => conversation.display_id)
    expect(response.parsed_body['meta']).to include('self_learning_enabled' => false, 'ai_blocked' => 'provider_missing')
  end

  it 'names the contact of a note by its phone when its name is a raw WhatsApp id' do
    contact = create(:contact, account: account, name: '5521999990000@c.us', phone_number: nil)
    create(:crm_knowledge_suggestion, :contact_memory, account: account, contact: contact)

    get path, headers: admin.create_new_auth_token

    expect(response.parsed_body['payload'].pluck('contact_name')).to include('(21) 99999-0000')
  end

  it 'approves with the edited text and moves it to the history' do
    post "#{path}/#{suggestion.id}/approve", params: { content: 'Até 30 dias com a nota.' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(CrmKnowledgeItem.last).to have_attributes(content: 'Até 30 dias com a nota.', source: 'ai_suggestion')
    expect(response.parsed_body['knowledge_item']).to include('id' => CrmKnowledgeItem.last.id, 'active' => true)

    get path, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload']).to be_empty
    expect(response.parsed_body['history'].first).to include('status' => 'approved', 'reviewed_by' => admin.available_name,
                                                             'content' => 'Até 30 dias com a nota.')
  end

  it 'rejects once and refuses a second review' do
    post "#{path}/#{suggestion.id}/reject", headers: admin.create_new_auth_token, as: :json
    expect(suggestion.reload.status).to eq('rejected')

    post "#{path}/#{suggestion.id}/approve", headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['message']).to eq(I18n.t('crm_knowledge.errors.already_reviewed'))
  end

  it 'is for administrators only and never shows another account' do
    post "#{path}/#{suggestion.id}/approve", headers: agent_user.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)

    foreign = create(:crm_knowledge_suggestion)
    post "#{path}/#{foreign.id}/approve", headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
    expect(CrmKnowledgeItem.count).to eq(0)
  end

  it 'approves a note about the contact' do
    memory = create(:crm_knowledge_suggestion, :contact_memory, account: account, contact: conversation.contact,
                                                                source_conversation: conversation)
    get path, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].first).to include('kind' => 'contact_memory', 'contact_name' => conversation.contact.name)

    post "#{path}/#{memory.id}/approve", headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body['contact_memory']).to include('contact_id' => conversation.contact_id,
                                                              'content' => 'Prefere falar depois das 18h.')
    expect(CrmContactMemory.last).to have_attributes(source: 'ai_suggestion', source_conversation_id: conversation.id)
  end

  it 'approves a fact of the company memory' do
    fact = create(:crm_knowledge_suggestion, :company_memory, account: account)
    get path, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].first).to include('kind' => 'company_memory', 'content' => fact.content)
    expect(response.parsed_body['meta']).to include('max_company_memory' => 300)

    post "#{path}/#{fact.id}/approve", headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body['company_memory']).to eq('id' => CrmCompanyMemory.last.id, 'content' => fact.content)
  end

  it 'approves a resposta rápida for the whole team' do
    reply = create(:crm_knowledge_suggestion, :canned_response, account: account, title: 'horario', source_conversation: conversation)
    get path, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].first).to include('kind' => 'canned_response', 'title' => 'horario')
    expect(response.parsed_body['meta']).to include('max_reply_code' => 30, 'max_reply' => 1_000)

    post "#{path}/#{reply.id}/approve", params: { title: 'horario_loja' }, headers: admin.create_new_auth_token, as: :json

    created = CannedResponse.last
    expect(response.parsed_body['canned_response']).to eq('id' => created.id, 'short_code' => 'horario_loja', 'content' => reply.content)
    expect(created).to have_attributes(account_id: account.id, short_code: 'horario_loja')
  end

  it 'explains when the shortcut of the resposta rápida is taken' do
    create(:canned_response, account: account, short_code: 'ocupado')
    reply = create(:crm_knowledge_suggestion, :canned_response, account: account, title: 'horario')

    post "#{path}/#{reply.id}/approve", params: { title: 'ocupado' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include(I18n.t('crm_knowledge.errors.reply_code_taken', code: 'ocupado'))
    expect(reply.reload.status).to eq('pending')
  end

  describe 'instruction suggestions' do
    let(:ai_agent) { create(:crm_ai_agent, account: account, name: 'Vendas', instructions: 'Seja cordial.') }
    let!(:instruction) do
      create(:crm_knowledge_suggestion, :instruction, account: account, crm_ai_agent: ai_agent, source_conversation: conversation,
                                                      content: 'Peça o número do pedido.')
    end

    it 'lists them with their agent' do
      get path, headers: admin.create_new_auth_token

      listed = response.parsed_body['payload'].find { |item| item['id'] == instruction.id }
      expect(listed).to include('kind' => 'instruction', 'content' => 'Peça o número do pedido.',
                                'crm_ai_agent' => { 'id' => ai_agent.id, 'name' => 'Vendas' })
      expect(response.parsed_body['payload'].find { |item| item['id'] == suggestion.id }['crm_ai_agent']).to be_nil
      expect(response.parsed_body['meta']).to include('max_instruction' => CrmKnowledgeSuggestion::MAX_INSTRUCTION)
    end

    it 'adds the edited text to the agent instructions when approved' do
      post "#{path}/#{instruction.id}/approve", params: { title: 'Trocas', content: 'Peça o número do pedido antes.' },
                                                headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(ai_agent.reload.instructions).to eq("Seja cordial.\n\nPeça o número do pedido antes.")
      expect(response.parsed_body['crm_ai_agent']).to eq('id' => ai_agent.id, 'name' => 'Vendas')
      expect(response.parsed_body['payload']).to include('status' => 'approved', 'title' => 'Trocas')
      expect(CrmKnowledgeItem.count).to eq(0)
    end

    it 'explains when the instructions have no room left' do
      ai_agent.update!(instructions: 'x' * CrmAiAgent::MAX_INSTRUCTIONS)

      post "#{path}/#{instruction.id}/approve", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_knowledge.errors.instructions_full'))
      expect(instruction.reload.status).to eq('pending')
    end

    it 'is for administrators only and never shows another account' do
      post "#{path}/#{instruction.id}/approve", headers: agent_user.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
      post "#{path}/#{instruction.id}/reject", headers: agent_user.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      foreign = create(:crm_knowledge_suggestion, :instruction)
      post "#{path}/#{foreign.id}/approve", headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)
      post "#{path}/#{foreign.id}/reject", headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)
      expect(foreign.crm_ai_agent.reload.instructions).to eq('Seja cordial.')
      expect(foreign.reload.status).to eq('pending')
      expect(ai_agent.reload.instructions).to eq('Seja cordial.')
    end
  end
end
