require 'rails_helper'

RSpec.describe 'CRM AI MCP accesses API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator, name: 'Ana Admin') }
  let(:agent_user) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_mcp_accesses" }
  let(:headers) { admin.create_new_auth_token }

  it 'shows the key when the access is created, with the default permissions' do
    post path, params: { name: ' Claude  do time ' }, headers: headers, as: :json

    expect(response).to have_http_status(:created)
    expect(response.headers['Cache-Control']).to include('no-store')
    payload = response.parsed_body['payload']
    token = payload['token']
    expect(token).to match(/\Acwai_[\w-]{43}\z/)
    expect(payload).to include('name' => 'Claude do time', 'can_save_drafts' => true, 'can_write_articles' => true, 'can_test' => false,
                               'can_publish' => false, 'created_by' => 'Ana Admin', 'last_used_at' => nil, 'working' => true,
                               'token_hint' => token.last(4))
  end

  it 'keeps only the digest of the key and never shows it again' do
    post path, params: { name: 'Claude' }, headers: headers, as: :json
    token = response.parsed_body['payload']['token']

    access = CrmAiMcpAccess.last
    expect(access.token_digest).to eq(Digest::SHA256.hexdigest(token))
    expect(access.attributes.values.map(&:to_s)).not_to include(include(token))
    expect(Audited::Audit.where(auditable: access).map { |audit| audit.audited_changes.to_json }.join).not_to include(token, access.token_digest)

    get path, headers: headers
    expect(response.body).not_to include(token, access.token_digest)
    expect(response.parsed_body['payload'].pluck('id')).to eq([access.id])
  end

  it 'changes the name and the permissions, and nothing else' do
    access = create(:crm_ai_mcp_access, account: account)

    patch "#{path}/#{access.id}", params: { name: 'Codex', can_test: true, token_digest: 'x', account_id: 0, revoked_at: Time.current },
                                  headers: headers, as: :json

    expect(response).to have_http_status(:success)
    expect(response.parsed_body['payload']).to include('name' => 'Codex', 'can_test' => true)
    expect(access.reload).to have_attributes(account_id: account.id, revoked_at: nil, token_digest: CrmAiMcpAccess.digest(access.token))
  end

  it 'revokes without deleting, and the access leaves the list' do
    access = create(:crm_ai_mcp_access, account: account)

    delete "#{path}/#{access.id}", headers: headers

    expect(response).to have_http_status(:no_content)
    expect(access.reload.revoked_at).to be_present
    get path, headers: headers
    expect(response.parsed_body['payload']).to eq([])
    patch "#{path}/#{access.id}", params: { can_publish: true }, headers: headers, as: :json
    expect(response).to have_http_status(:not_found)
  end

  it 'tells when who created it is no longer an administrator' do
    access = create(:crm_ai_mcp_access, account: account)
    access.created_by.account_users.find_by(account: account).update!(role: :agent)

    get path, headers: headers

    expect(response.parsed_body['payload'].first['working']).to be(false)
  end

  it 'asks for a name and refuses more than the limit' do
    post path, params: { name: ' ' }, headers: headers, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_mcp_accesses.errors.name_blank'))

    create_list(:crm_ai_mcp_access, CrmAiMcpAccess::MAX_PER_ACCOUNT, account: account, created_by: admin)
    post path, params: { name: 'Outro' }, headers: headers, as: :json
    expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_mcp_accesses.errors.too_many', max: 10))

    CrmAiMcpAccess.last.revoke!
    post path, params: { name: 'Outro' }, headers: headers, as: :json
    expect(response).to have_http_status(:created)
  end

  it 'is only for administrators of the account, with the module on' do
    access = create(:crm_ai_mcp_access, account: account)
    other = create(:user, account: create(:account), role: :administrator)

    [agent_user, other].each do |user|
      get path, headers: user.create_new_auth_token
      expect(response).to have_http_status(:unauthorized)
      post path, params: { name: 'x' }, headers: user.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
      delete "#{path}/#{access.id}", headers: user.create_new_auth_token
      expect(response).to have_http_status(:unauthorized)
    end

    foreign = create(:crm_ai_mcp_access)
    delete "#{path}/#{foreign.id}", headers: headers
    expect(response).to have_http_status(:not_found)

    account.disable_features!('ai_agents')
    get path, headers: headers
    expect(response).to have_http_status(:forbidden)
  end

  it 'cannot be created with the token of a bot' do
    bot = create(:agent_bot, account: account)

    post path, params: { name: 'x' }, headers: { api_access_token: bot.access_token.token }, as: :json

    expect(response).to have_http_status(:unauthorized)
    expect(CrmAiMcpAccess.count).to eq(0)
  end
end
