require 'rails_helper'

RSpec.describe 'Custom Roles API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:account_user) { agent.account_users.find_by(account: account) }
  let!(:custom_role) { create(:custom_role, account: account, name: 'Vendas') }
  let(:other_account_role) { create(:custom_role) }
  let(:url) { "/api/v1/accounts/#{account.id}/custom_roles" }

  def headers_of(user)
    user.create_new_auth_token
  end

  it 'refuses everything to who is not an administrator, also with a custom role' do
    account_user.update!(custom_role: custom_role)
    body = { custom_role: { name: 'Mine', permissions: CustomRole::PERMISSIONS } }

    get url, headers: headers_of(agent), as: :json
    expect(response).to have_http_status(:unauthorized)
    post url, params: body, headers: headers_of(agent), as: :json
    expect(response).to have_http_status(:unauthorized)
    patch "#{url}/#{custom_role.id}", params: body, headers: headers_of(agent), as: :json
    expect(response).to have_http_status(:unauthorized)
    delete "#{url}/#{custom_role.id}", headers: headers_of(agent), as: :json
    expect(response).to have_http_status(:unauthorized)
    expect(custom_role.reload.name).to eq('Vendas')
  end

  it 'lists the roles of the account with how many people have each one' do
    other_account_role
    account_user.update!(custom_role: custom_role)

    get url, headers: headers_of(admin), as: :json

    expect(response).to have_http_status(:success)
    expect(response.parsed_body.pluck('id', 'people_count')).to eq([[custom_role.id, 1]])
  end

  it 'creates and updates a role, and the audit log keeps both' do
    post url, params: { custom_role: { name: 'Suporte', description: 'Fila', permissions: %w[conversation_unassigned_manage contact_view] } },
              headers: headers_of(admin), as: :json
    expect(response).to have_http_status(:success)
    created = account.custom_roles.find(response.parsed_body['id'])
    expect(created.permissions).to eq(%w[conversation_unassigned_manage contact_view])

    patch "#{url}/#{created.id}", params: { custom_role: { permissions: ['conversation_participating_manage'] } },
                                  headers: headers_of(admin), as: :json
    expect(response).to have_http_status(:success)
    expect(created.reload.permissions).to eq(['conversation_participating_manage'])

    get "/api/v1/accounts/#{account.id}/audit_logs", headers: headers_of(admin), as: :json
    logs = response.parsed_body['audit_logs'].select { |log| log['auditable_type'] == 'CustomRole' && log['auditable_id'] == created.id }
    expect(logs.pluck('action')).to match_array(%w[create update])
  end

  it 'refuses a role without a conversation level' do
    post url, params: { custom_role: { name: 'Suporte', permissions: ['contact_view'] } }, headers: headers_of(admin), as: :json

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['message']).to eq(I18n.t('errors.custom_role.conversation_level'))
  end

  it 'does not touch a role of another account' do
    patch "#{url}/#{other_account_role.id}", params: { custom_role: { name: 'Mine' } }, headers: headers_of(admin), as: :json
    expect(response).to have_http_status(:not_found)
    delete "#{url}/#{other_account_role.id}", headers: headers_of(admin), as: :json
    expect(response).to have_http_status(:not_found)
  end

  describe 'DELETE' do
    before { account_user.update!(custom_role: custom_role) }

    def delete_role(replacement = nil)
      delete "#{url}/#{custom_role.id}", params: { replacement_role: replacement }, headers: headers_of(admin), as: :json
    end

    it 'asks where the people go when the role is in use' do
      delete_role

      expect(response).to have_http_status(:unprocessable_content)
      expect(account_user.reload.custom_role).to eq(custom_role)
    end

    it 'moves the people to the Agent role' do
      delete_role('agent')

      expect(response).to have_http_status(:success)
      expect(account_user.reload).to have_attributes(custom_role_id: nil, role: 'agent')
      expect(account_user.audits.last.audited_changes).to eq('custom_role_id' => [custom_role.id, nil])
    end

    it 'moves the people to another role of the account only' do
      delete_role(other_account_role.id)
      expect(response).to have_http_status(:not_found)

      other = create(:custom_role, account: account)
      delete_role(other.id)
      expect(response).to have_http_status(:success)
      expect(account_user.reload.custom_role).to eq(other)
      expect(CustomRole.exists?(custom_role.id)).to be(false)
    end
  end
end
