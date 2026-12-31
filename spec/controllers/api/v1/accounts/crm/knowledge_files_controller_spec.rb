# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'CRM knowledge files API', :knowledge_files, type: :request do
  include_context 'with the account AI'

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent_user) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/knowledge_files" }
  let(:topic) { { 'title' => 'Prazo de troca', 'subject' => 'policies', 'content' => 'Trocas em até 30 dias' } }

  def send_file(bytes, name, type: 'application/octet-stream', as_user: admin)
    upload = Rack::Test::UploadedFile.new(StringIO.new(bytes), type, true, original_filename: name)
    post path, params: { file: upload }, headers: as_user.create_new_auth_token
  end

  def payload
    response.parsed_body['payload']
  end

  before { ai_setting.update!(enabled: true) }

  # A new file waits in review; one kept from before stays ready while its topics wait.
  def file_with_topics(topics, status: 'review', **attributes)
    file = create(:crm_knowledge_file, account: account, text: 'Trocas em até 30 dias', **attributes)
    draft = Crm::Knowledge::Topics.new_draft.merge('status' => 'ready', 'topics' => topics)
    file.tap { file.update!(status: status, topics_draft: draft) }
  end

  def confirm(file, topics, token: file.topics_draft['token'])
    post "#{path}/#{file.id}/confirm_topics", params: { token: token, topics: topics }, headers: admin.create_new_auth_token, as: :json
  end

  it 'receives a file, reads it and lists it' do
    bytes = docx_bytes(docx_paragraph('Trocas em até 30 dias'))
    send_file(bytes, 'Política de trocas.docx')

    expect(response).to have_http_status(:created)
    expect(payload).to include('name' => 'Política de trocas.docx', 'kind' => 'docx', 'status' => 'reading',
                               'byte_size' => bytes.bytesize, 'active' => true)
    expect(CrmKnowledgeFile.last).to have_attributes(account_id: account.id, created_by: admin)

    Crm::Knowledge::FileImport.new(CrmKnowledgeFile.last).perform
    get path, headers: admin.create_new_auth_token
    expect(payload.pluck('status')).to eq(['review'])
    expect(payload.first['topics']).to include('status' => 'working', 'count' => 0)
    expect(payload.first).not_to have_key('text')
    expect(response.parsed_body['meta']).to include('max_file_size' => 10.megabytes, 'kinds' => %w[pdf docx txt md csv xlsx])
  end

  # The reader runs in another process and takes the row as soon as it is there.
  it 'has the bytes stored before the reader is called' do
    stored = nil
    allow(Crm::Knowledge::ReadFilesJob).to receive(:perform_later) do
      stored = CrmKnowledgeFile.last.file.blob.then { |blob| blob.service.exist?(blob.key) }
    end

    send_file('Trocas em até 30 dias', 'trocas.txt')

    expect(stored).to be(true)
  end

  it 'leaves nothing stored when the file cannot be saved' do
    allow(CrmKnowledgeItem).to receive(:base_full?).and_return(false, true)
    perform_enqueued_jobs(only: ActiveStorage::PurgeJob) { send_file('oi', 'a.txt') }

    expect(response).to have_http_status(:unprocessable_content)
    expect([CrmKnowledgeFile.count, ActiveStorage::Blob.count]).to eq([0, 0])
  end

  it 'shows the text, turns off and deletes' do
    file = create(:crm_knowledge_file, account: account, name: 'a.txt', text: 'Trocas em até 30 dias')
    get "#{path}/#{file.id}", headers: admin.create_new_auth_token
    expect(payload['text']).to eq('Trocas em até 30 dias')

    patch "#{path}/#{file.id}", params: { active: false, name: 'x', account_id: 0 }, headers: admin.create_new_auth_token, as: :json
    expect(file.reload).to have_attributes(active: false, name: 'a.txt', account_id: account.id)

    delete "#{path}/#{file.id}", headers: admin.create_new_auth_token
    expect(response).to have_http_status(:no_content)
    expect([CrmKnowledgeFile.count, CrmKnowledgeChunk.count]).to eq([0, 0])
  end

  it 'downloads the original, always as an attachment' do
    bytes = pdf_bytes('Tabela de preços')
    send_file(bytes, 'tabela.pdf')

    get "#{path}/#{payload['id']}/download", headers: admin.create_new_auth_token

    expect(response.body.b).to eq(bytes.b)
    expect(response.headers['Content-Disposition']).to start_with('attachment')
    expect(response.headers).to include('X-Content-Type-Options' => 'nosniff', 'Content-Type' => 'application/octet-stream')
  end

  it 'takes no file while the account has no AI ready' do
    ai_setting.update!(enabled: false)
    send_file('Trocas em até 30 dias', 'trocas.txt')

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['message']).to eq(I18n.t('crm_knowledge.errors.ai_required'))
    expect([CrmKnowledgeFile.count, ActiveStorage::Blob.count]).to eq([0, 0])

    get path, headers: admin.create_new_auth_token
    expect(response.parsed_body['meta']).to include('ai_blocked' => 'disabled')
  end

  it 'shows the topics waiting, and turns them into articles only when they are confirmed, erasing the file' do
    file = file_with_topics([topic], status: 'ready', name: 'trocas.txt')
    agent = create(:crm_ai_agent, account: account, knowledge_scope: 'selected', knowledge_file_ids: [file.id])
    get "#{path}/#{file.id}", headers: admin.create_new_auth_token
    expect(payload).to include('topics_token' => file.topics_draft['token'], 'topics_list' => [topic])
    expect(CrmKnowledgeItem.count).to eq(0)

    perform_enqueued_jobs(only: ActiveStorage::PurgeJob) { confirm(file, [topic.merge('title' => 'Trocas')]) }

    expect(response).to have_http_status(:ok)
    expect(payload).to eq('created' => 1)
    expect(CrmKnowledgeItem.sole).to have_attributes(account_id: account.id, title: 'Trocas', subject: 'policies', active: true,
                                                     file_name: 'trocas.txt', content: 'Trocas em até 30 dias', created_by: admin)
    expect([CrmKnowledgeFile.count, CrmKnowledgeChunk.count, ActiveStorage::Blob.count]).to eq([0, 0, 0])
    expect(agent.reload).to have_attributes(knowledge_item_ids: [CrmKnowledgeItem.sole.id], knowledge_file_ids: [])
  end

  it 'keeps the file when the topics changed, came empty, cannot be saved or do not fit' do
    file = file_with_topics([topic])

    confirm(file, [topic], token: 'old')
    expect(response).to have_http_status(:conflict)
    confirm(file, [])
    expect(response).to have_http_status(:unprocessable_content)
    confirm(file, [topic, topic.merge('content' => 'a' * (CrmKnowledgeItem::MAX_CONTENT + 1))])
    expect(response).to have_http_status(:unprocessable_content)

    stub_const('CrmKnowledgeItem::MAX_PER_ACCOUNT', 2)
    create(:crm_knowledge_item, account: account)
    confirm(file, [topic, topic])
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['message']).to eq(I18n.t('crm_knowledge.errors.topics_too_many', count: 1))

    expect([CrmKnowledgeItem.count, file.reload.status, file.text]).to eq([1, 'review', 'Trocas em até 30 dias'])
  end

  it 'starts and cancels the separation of a file kept from before, which stays in use' do
    file = create(:crm_knowledge_file, account: account, text: 'Trocas em até 30 dias')

    post "#{path}/#{file.id}/topics", headers: admin.create_new_auth_token
    expect(response).to have_http_status(:ok)
    expect(file.reload).to have_attributes(status: 'ready', topics_draft: include('status' => 'working'))

    post "#{path}/#{file.id}/topics", headers: admin.create_new_auth_token
    expect(response).to have_http_status(:unprocessable_content)

    delete "#{path}/#{file.id}/topics", headers: admin.create_new_auth_token
    expect(file.reload).to have_attributes(status: 'ready', topics_draft: nil, text: 'Trocas em até 30 dias')
  end

  it 'refuses what is not an accepted file, saying which ones are' do
    stub_const('CrmKnowledgeFile::MAX_SIZE', 100)
    {
      %w[oi foto.png] => 'file_type',
      %w[oi sem-extensao] => 'file_type',
      ['a' * 101, 'grande.txt'] => 'file_big',
      ['', 'vazio.txt'] => 'file_empty',
      ["MZ\x00\x01", 'programa.pdf'] => 'file_mismatch',
      ["\x89PNG\r\n\x1A\n\x00", 'foto.txt'] => 'file_mismatch'
    }.each do |(bytes, name), key|
      send_file(bytes, name)

      expect(response).to have_http_status(:unprocessable_content), name
      expect(response.parsed_body['message']).to include(I18n.t("crm_knowledge.errors.#{key}", max: 0).split('%').first[0, 20]), name
    end
    post path, headers: admin.create_new_auth_token
    expect(response).to have_http_status(:unprocessable_content)
    expect([CrmKnowledgeFile.count, ActiveStorage::Blob.count]).to eq([0, 0])
  end

  it 'answers in Portuguese with the formats and the limit' do
    account.update!(locale: 'pt_BR')
    send_file('oi', 'foto.png')

    expect(response.parsed_body['message']).to match(/PDF.*Word.*Excel|PDF.*\.docx.*\.xlsx/i).and include('10 MB')
  end

  it 'is for administrators only' do
    file = create(:crm_knowledge_file, account: account)
    headers = agent_user.create_new_auth_token

    get path, headers: headers
    expect(response).to have_http_status(:unauthorized)
    send_file('oi', 'a.txt', as_user: agent_user)
    expect(response).to have_http_status(:unauthorized)
    get "#{path}/#{file.id}", headers: headers
    expect(response).to have_http_status(:unauthorized)
    get "#{path}/#{file.id}/download", headers: headers
    expect(response).to have_http_status(:unauthorized)
    patch "#{path}/#{file.id}", params: { active: false }, headers: headers, as: :json
    expect(response).to have_http_status(:unauthorized)
    delete "#{path}/#{file.id}", headers: headers
    expect(response).to have_http_status(:unauthorized)
    expect(file.reload).to be_active
  end

  it 'lets only administrators separate, cancel and confirm topics' do
    file = file_with_topics([topic])

    [[:post, 'topics'], [:delete, 'topics'], [:post, 'confirm_topics']].each do |verb, action|
      public_send(verb, "#{path}/#{file.id}/#{action}", headers: agent_user.create_new_auth_token)
      expect(response).to have_http_status(:unauthorized), "#{verb} #{action}"
    end
    expect(file.reload.topics_draft).to include('status' => 'ready', 'topics' => [topic])
  end

  it 'never reaches the files of another account' do
    foreign = create(:crm_knowledge_file, text: 'Segredo')
    headers = admin.create_new_auth_token

    get path, headers: headers
    expect(payload).to eq([])
    [[:get, ''], [:get, '/download'], [:patch, ''], [:delete, ''], [:post, '/topics'], [:delete, '/topics'],
     [:post, '/confirm_topics']].each do |verb, suffix|
      public_send(verb, "#{path}/#{foreign.id}#{suffix}", headers: headers)
      expect(response).to have_http_status(:not_found), "#{verb}#{suffix}"
    end
    get "/api/v1/accounts/#{foreign.account_id}/crm/knowledge_files/#{foreign.id}/download", headers: headers
    expect(response).to have_http_status(:unauthorized)
    expect(foreign.reload).to be_active
  end
end
