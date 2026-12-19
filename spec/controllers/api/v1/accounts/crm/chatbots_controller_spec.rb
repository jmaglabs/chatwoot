require 'rails_helper'

RSpec.describe 'CRM chatbots API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/chatbots" }
  let(:flow) { build(:crm_chatbot_version).flow }
  let(:chatbot) { create(:crm_chatbot, account: account, name: 'Vendas', flow: flow) }

  def call(verb, path, params = nil, user: admin)
    public_send(verb, path, params: params, headers: user.create_new_auth_token, as: :json)
    response.parsed_body if response.body.present?
  end

  def payload(...)
    call(...)['payload']
  end

  it 'creates, edits, publishes and lists a chatbot', :aggregate_failures do
    created = payload(:post, path, { name: ' Vendas ', description: 'Primeiro contato', flow: flow })
    expect(response).to have_http_status(:created)
    expect(created).to include('name' => 'Vendas', 'enabled' => true, 'has_draft' => true, 'published' => nil, 'flow' => flow)

    item = "#{path}/#{created['id']}"
    expect(payload(:post, "#{item}/publish")).to include('has_draft' => false, 'published' => include('number' => 1, 'user_name' => admin.name))
    expect(payload(:patch, item, { name: 'Loja', enabled: false })).to include('name' => 'Loja', 'enabled' => false, 'flow' => flow)

    expect(payload(:get, path)).to contain_exactly(include('name' => 'Loja', 'inboxes' => [], 'active_conversations' => 0))
    expect(payload(:get, path).first).not_to have_key('flow')

    call(:delete, item)
    expect(response).to have_http_status(:ok)
    expect(CrmChatbot.count).to eq(0)
  end

  it 'keeps the draft apart from what is live, and drops it' do
    changed = flow.merge('start' => nil)
    expect(payload(:put, "#{path}/#{chatbot.id}/draft", { flow: changed })).to include('flow' => changed, 'has_draft' => true)
    expect(chatbot.reload.published_version.flow).to eq(flow)
    expect(payload(:delete, "#{path}/#{chatbot.id}/draft")).to include('flow' => flow, 'has_draft' => false)
  end

  it 'says what is missing on each block' do
    flow['blocks'][0]['text'] = ''
    call(:put, "#{path}/#{chatbot.id}/draft", { flow: flow })
    body = call(:post, "#{path}/#{chatbot.id}/publish")

    expect(response).to have_http_status(:unprocessable_entity)
    expect(body).to eq('message' => I18n.t('crm_chatbots.errors.text_blank'),
                       'problems' => [{ 'block_id' => 'b1', 'message' => I18n.t('crm_chatbots.errors.text_blank') }])
  end

  it 'refuses what is not a flow and a repeated name' do
    [nil, 'x', { blocks: 1 }].each do |strange|
      call(:put, "#{path}/#{chatbot.id}/draft", { flow: strange })
      expect(response).to have_http_status(:unprocessable_entity)
    end

    expect(call(:post, path, { name: 'vendas' })).to include('message' => I18n.t('crm_chatbots.errors.name_taken'), 'attributes' => ['name'])
    call(:post, path, { name: 'Novo', flow: { blocks: 1 } })
    expect(account.reload && CrmChatbot.where(name: 'Novo')).to be_empty
  end

  it 'answers the errors in the language of the account' do
    chatbot
    account.update!(locale: 'pt_BR')
    body = call(:post, path, { name: 'vendas' })

    expect(body['message']).to eq(I18n.t('crm_chatbots.errors.name_taken', locale: :pt_BR))
    expect(body['field_errors']).to eq('name' => [I18n.t('crm_chatbots.errors.name_taken', locale: :pt_BR)])
  end

  it 'makes copies that are in no inbox' do
    names = Array.new(2) { payload(:post, "#{path}/#{chatbot.id}/duplicate")['name'] }
    expect(names).to eq(['Vendas (copy)', 'Vendas (copy 2)'])
    expect(CrmChatbot.find_by!(name: names.first)).to have_attributes(published_version: nil, draft: flow, inboxes: [])
  end

  it 'shows old versions and brings one back as the draft' do
    call(:put, "#{path}/#{chatbot.id}/draft", { flow: flow.merge('triggers' => [{ 'type' => 'first_contact' }]) })
    call(:post, "#{path}/#{chatbot.id}/publish")
    versions = "#{path}/#{chatbot.id}/versions"

    list = payload(:get, versions)
    expect(list.pluck('current')).to eq([true, false])
    old = "#{versions}/#{list.last['id']}"
    expect(payload(:get, old)['flow']).to eq(flow)
    expect(payload(:post, "#{old}/restore")).to include('flow' => flow, 'has_draft' => true)
  end

  it 'keeps the files of the messages in the chatbot and in its copy', :aggregate_failures do
    file = ->(name, type) { fixture_file_upload(Rails.root.join('spec/assets', name), type) }
    upload = ->(name, type) { post "#{path}/#{chatbot.id}/media", params: { file: file.call(name, type) }, headers: admin.create_new_auth_token }

    upload.call('avatar.png', 'image/png')
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include('file_type' => 'image', 'name' => 'avatar.png', 'blob_id' => chatbot.files.blobs.first.id)

    upload.call('sample.mov', 'video/quicktime')
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['message']).to eq(I18n.t('crm_chatbots.media.type'))
    post "#{path}/#{chatbot.id}/media", headers: admin.create_new_auth_token
    expect(response).to have_http_status(:unprocessable_entity)

    agent = create(:user, account: account, role: :agent)
    post "#{path}/#{chatbot.id}/media", params: { file: file.call('avatar.png', 'image/png') }, headers: agent.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)

    copy = payload(:post, "#{path}/#{chatbot.id}/duplicate")
    expect(CrmChatbot.find(copy['id']).files.blobs).to eq(chatbot.files.blobs)
  end

  it 'tests the flow on the editor without saving or sending it', :aggregate_failures do
    menu = { 'triggers' => [{ 'type' => 'any_message' }], 'start' => 'm',
             'blocks' => [{ 'id' => 'm', 'type' => 'menu', 'text' => 'Escolha', 'options' => [{ 'title' => 'Vendas', 'next' => 'f' }] },
                          { 'id' => 'f', 'type' => 'end', 'text' => 'Até logo' }] }
    started = call(:post, "#{path}/#{chatbot.id}/test", { flow: menu, event: 'start' })
    expect(started).to include('messages' => [{ 'text' => 'Escolha', 'options' => ['Vendas'] }], 'block_id' => 'm')

    ended = call(:post, "#{path}/#{chatbot.id}/test", { flow: menu, event: 'reply', text: 'vendas', state: started['state'] })
    expect(ended).to include('messages' => [{ 'text' => 'Até logo' }], 'outcome' => { 'kind' => 'completed' }, 'state' => nil)
    expect(chatbot.reload).to have_attributes(draft: nil)
    expect(CrmOutboundMessage.count).to eq(0)

    call(:post, "#{path}/#{chatbot.id}/test", { flow: { 'blocks' => 'x' }, event: 'start' })
    expect(response).to have_http_status(:unprocessable_entity)
    call(:post, "#{path}/#{chatbot.id}/test", { flow: menu, event: 'reply', text: '', state: started['state'] })
    expect(response).to have_http_status(:unprocessable_entity)
    # The block it waited on left the editor: start again, no crash.
    changed = menu.merge('start' => 'f', 'blocks' => menu['blocks'].reject { |block| block['id'] == 'm' })
    stale = call(:post, "#{path}/#{chatbot.id}/test", { flow: changed, event: 'reply', text: 'vendas', state: started['state'] })
    expect(response).to have_http_status(:unprocessable_entity)
    expect(stale['message']).to eq(I18n.t('crm_chatbots.test.invalid'))

    # How it starts does not matter in the test; an unfinished block does.
    call(:post, "#{path}/#{chatbot.id}/test", { flow: menu.merge('triggers' => []), event: 'start' })
    expect(response).to have_http_status(:ok)
    unfinished = menu.merge('blocks' => [menu['blocks'].first.merge('text' => '')] + menu['blocks'].drop(1))
    problems = call(:post, "#{path}/#{chatbot.id}/test", { flow: unfinished, event: 'start' })
    expect(response).to have_http_status(:unprocessable_entity)
    expect(problems['problems']).to eq([{ 'block_id' => 'm', 'message' => I18n.t('crm_chatbots.errors.text_blank') }])
  end

  it 'is only for administrators of the account, with the module on' do
    agent = create(:user, account: account, role: :agent)
    call(:get, path, user: agent)
    expect(response).to have_http_status(:unauthorized)
    call(:get, "#{path}/#{chatbot.id}/versions", user: agent)
    expect(response).to have_http_status(:unauthorized)

    call(:get, "#{path}/#{create(:crm_chatbot).id}")
    expect(response).to have_http_status(:not_found)

    account.disable_features!('chatbots')
    call(:get, path)
    expect(response).to have_http_status(:forbidden)
  end
end
