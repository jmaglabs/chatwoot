require 'rails_helper'

# Cérebro: the subject a person files what the AI knows under.
RSpec.describe 'CRM knowledge subjects', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:base) { "/api/v1/accounts/#{account.id}/crm" }

  def send_change(path, params, method: :patch)
    public_send(method, "#{base}/#{path}", params: params, headers: admin.create_new_auth_token, as: :json)
  end

  def payload
    response.parsed_body['payload']
  end

  it 'files an article without editing it: the date, the order the AI reads and the editor stay' do
    editor = create(:user, account: account, role: :administrator)
    older = create(:crm_knowledge_item, account: account, updated_by: editor, updated_at: 2.days.ago)
    newer = create(:crm_knowledge_item, account: account, updated_at: 1.day.ago)
    date = older.reload.updated_at

    send_change("knowledge_items/#{older.id}", { subject: 'sales' })

    expect(response).to have_http_status(:ok)
    expect(payload).to include('subject' => 'sales')
    expect(older.reload).to have_attributes(subject: 'sales', updated_at: date, updated_by: editor)
    expect(CrmKnowledgeItem.where(account: account).recent_first.map(&:id)).to eq([newer.id, older.id])

    send_change("knowledge_items/#{older.id}", { subject: nil })
    expect(older.reload).to have_attributes(subject: nil, updated_at: date)
  end

  it 'keeps saving the date of the changes to the text' do
    item = create(:crm_knowledge_item, account: account, updated_at: 1.day.ago)

    send_change("knowledge_items/#{item.id}", { subject: 'sales', content: 'Outro texto.' })

    expect(item.reload).to have_attributes(subject: 'sales', content: 'Outro texto.', updated_by: admin)
    expect(item.updated_at).to be_within(1.minute).of(Time.current)
    expect(item.record_timestamps).to be(true)
  end

  it 'keeps the date after a filing that was refused' do
    item = create(:crm_knowledge_item, account: account, updated_at: 1.day.ago)
    date = item.reload.updated_at

    send_change("knowledge_items/#{item.id}", { subject: 'anything' })

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['message']).to include(I18n.t('crm_knowledge.errors.subject_invalid'))
    expect(item.reload).to have_attributes(subject: nil, updated_at: date)
  end

  it 'files a file and a fact of the company memory, keeping their dates' do
    file = create(:crm_knowledge_file, account: account, updated_at: 1.day.ago)
    fact = create(:crm_company_memory, account: account, updated_at: 1.day.ago)
    dates = [file.reload.updated_at, fact.reload.updated_at]

    send_change("knowledge_files/#{file.id}", { subject: 'policies' })
    expect(payload).to include('subject' => 'policies')
    send_change("company_memories/#{fact.id}", { subject: 'company' })
    expect(payload).to include('subject' => 'company')

    expect([file.reload.updated_at, fact.reload.updated_at]).to eq(dates)

    send_change("knowledge_files/#{file.id}", { subject: 'anything' })
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['message']).to include(I18n.t('crm_knowledge.errors.subject_invalid'))
  end

  it 'takes the subject when something is created, and none when it comes empty' do
    allow(Crm::AiTeam).to receive(:blocked_reason).and_return(nil) # sending a file needs an AI ready
    send_change('knowledge_items', { title: 'Entrega', content: 'Até 5 dias.', subject: 'support' }, method: :post)
    expect(payload).to include('subject' => 'support')

    send_change('company_memories', { content: 'Abrimos às 9h.', subject: '' }, method: :post)
    expect(payload).to include('subject' => nil)

    upload = Rack::Test::UploadedFile.new(StringIO.new('Trocas em até 30 dias'), 'text/plain', true, original_filename: 'trocas.txt')
    post "#{base}/knowledge_files", params: { file: upload, subject: 'policies' }, headers: admin.create_new_auth_token
    expect(payload).to include('subject' => 'policies')
  end

  it 'keeps the new version of an article under the subject of the one it replaces' do
    original = create(:crm_knowledge_item, account: account, subject: 'offer')
    version = create(:crm_knowledge_item, account: account, source: 'mcp', active: false, replaces: original)

    version.update!(active: true)

    expect(version.reload).to have_attributes(subject: 'offer', replaces_id: nil)
    expect(original.reload).not_to be_active
  end

  it 'gives a common agent no new power' do
    item = create(:crm_knowledge_item, account: account)
    agent_user = create(:user, account: account, role: :agent)

    patch "#{base}/knowledge_items/#{item.id}", params: { subject: 'sales' }, headers: agent_user.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unauthorized)
    expect(item.reload.subject).to be_nil
  end
end
