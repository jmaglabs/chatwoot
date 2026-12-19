# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'CRM knowledge files API', :knowledge_files, type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent_user) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/knowledge_files" }

  def send_file(bytes, name, type: 'application/octet-stream', as_user: admin)
    upload = Rack::Test::UploadedFile.new(StringIO.new(bytes), type, true, original_filename: name)
    post path, params: { file: upload }, headers: as_user.create_new_auth_token
  end

  def payload
    response.parsed_body['payload']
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
    expect(payload.pluck('status')).to eq(['ready'])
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

  it 'never reaches the files of another account' do
    foreign = create(:crm_knowledge_file, text: 'Segredo')
    headers = admin.create_new_auth_token

    get path, headers: headers
    expect(payload).to eq([])
    [[:get, ''], [:get, '/download'], [:patch, ''], [:delete, '']].each do |verb, suffix|
      public_send(verb, "#{path}/#{foreign.id}#{suffix}", headers: headers)
      expect(response).to have_http_status(:not_found), "#{verb}#{suffix}"
    end
    get "/api/v1/accounts/#{foreign.account_id}/crm/knowledge_files/#{foreign.id}/download", headers: headers
    expect(response).to have_http_status(:unauthorized)
    expect(foreign.reload).to be_active
  end
end
