require 'rails_helper'

RSpec.describe 'Audit Logs API', type: :request do
  let(:account) { create(:account) }
  let(:administrator) { create(:user, account: account, role: :administrator, name: 'Ana Admin') }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/audit_logs" }

  def logs
    response.parsed_body.fetch('audit_logs')
  end

  describe 'GET /api/v1/accounts/:account_id/audit_logs' do
    it 'rejects anonymous requests' do
      get path, as: :json
      expect(response).to have_http_status(:unauthorized)
    end

    it 'rejects agents' do
      get path, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
    end

    context 'when an administrator changes the account through the API' do
      let(:headers) { administrator.create_new_auth_token }

      before do
        headers # cria o administrador antes de limpar
        Audited::Audit.delete_all
        webhook = { url: 'https://hooks.example.com/in?token=supersecret', subscriptions: ['message_created'] }
        post "/api/v1/accounts/#{account.id}/webhooks", headers: headers, params: { webhook: webhook }, as: :json
        post "/api/v1/accounts/#{account.id}/teams", headers: headers, params: { name: 'suporte' }, as: :json
      end

      it 'lists the changes newest first, with author and IP, scoped to the account' do
        create(:team, account: create(:account), name: 'outra conta')

        get path, headers: headers, as: :json

        expect(response).to have_http_status(:success)
        body = response.parsed_body
        expect(body.slice('current_page', 'per_page', 'total_entries')).to eq('current_page' => 1, 'per_page' => 25, 'total_entries' => 2)
        expect(logs.pluck('auditable_type', 'action')).to eq([%w[Team create], %w[Webhook create]])
        expect(logs.first['user_id']).to eq(administrator.id)
        expect(logs.first['remote_address']).to be_present
        expect(logs.first['created_at']).to be_a(Integer)
      end

      it 'never exposes the webhook URL or secret' do
        get path, headers: headers, as: :json

        expect(response.body).not_to include('supersecret')
        webhook_log = logs.find { |log| log['auditable_type'] == 'Webhook' }
        expect(webhook_log['audited_changes']['url']).to eq('[REDACTED]')
      end

      it 'filters by type, text, period and sort order' do
        get path, headers: headers, params: { types: ['Team'] }
        expect(logs.pluck('auditable_type')).to eq(['Team'])

        get path, headers: headers, params: { q: 'suporte' }
        expect(logs.pluck('auditable_type')).to eq(['Team'])

        get path, headers: headers, params: { q: 'Ana Admin' }
        expect(logs.size).to eq(2)

        get path, headers: headers, params: { since: 2.days.ago.to_i, until: 1.day.ago.to_i }
        expect(logs).to be_empty

        get path, headers: headers, params: { sort: 'asc' }
        expect(logs.pluck('auditable_type')).to eq(%w[Webhook Team])
      end
    end

    it 'keeps listing the AI budget changes made in Super Admin before the budget moved to the account' do
      headers = administrator.create_new_auth_token
      super_admin = create(:super_admin)
      Audited.audit_class.as_user(super_admin) do
        create(:crm_ai_setting, account: account, monthly_budget_cents: 15_000)
      end
      create(:team, account: account)

      get path, headers: headers, params: { types: ['CrmAiSetting'] }

      expect(logs.size).to eq(1)
      expect(logs.first).to include('auditable_type' => 'CrmAiSetting', 'action' => 'create', 'user_id' => super_admin.id,
                                    'audited_changes' => hash_including('monthly_budget_cents' => 15_000, 'alert_threshold_percent' => 80))
      expect(logs.first['audited_changes']).not_to have_key('api_key')
    end

    # Eventos vistos em produção sem rótulo nem filtro (20/12/2026).
    context 'with events that had no filter of their own' do
      let(:headers) { administrator.create_new_auth_token }
      let(:super_admin) { create(:super_admin) }

      before do
        headers
        Audited::Audit.delete_all
        create(:team, account: account)
        create(:crm_chatbot, account: account)
        [['SuperAdmin', super_admin], ['User', administrator]].each do |type, user|
          Audited::Audit.create!(auditable_type: type, auditable_id: user.id, associated: account, user: user, action: 'sign_in')
        end
        Audited::Audit.create!(auditable_type: 'CustomFilter', auditable_id: 1, associated: account, action: 'create')
      end

      it 'lists the old super admin sign ins under sign in and out' do
        get path, headers: headers, params: { types: ['User'] }

        expect(logs.pluck('auditable_type')).to contain_exactly('User', 'SuperAdmin')
      end

      it 'names who did it, whatever the kind of user, and leaves the system blank' do
        get path, headers: headers, as: :json

        names = logs.to_h { |log| [log['auditable_type'], log['user_name']] }
        expect(names).to include('SuperAdmin' => super_admin.available_name, 'User' => administrator.available_name, 'CustomFilter' => nil)
        expect(logs.first).not_to have_key('user_kind')
      end

      it 'filters the chatbots, and puts the types with no filter under Other' do
        get path, headers: headers, params: { types: ['CrmChatbot'] }
        expect(logs.pluck('auditable_type')).to eq(['CrmChatbot'])

        get path, headers: headers, params: { types: ['Other'] }
        expect(logs.pluck('auditable_type')).to eq(['CustomFilter'])

        get path, headers: headers, params: { types: %w[Other Team] }
        expect(logs.pluck('auditable_type')).to contain_exactly('CustomFilter', 'Team')
      end
    end

    it 'shows the account user link so the panel can name the agent' do
      account_user = agent.account_users.first
      AuditLogs::Recorder.with_actor(administrator, nil) { account_user.update!(role: :administrator) }

      get path, headers: administrator.create_new_auth_token, as: :json

      log = logs.find { |entry| entry['auditable_type'] == 'AccountUser' && entry['action'] == 'update' }
      expect(log['auditable']).to eq('id' => account_user.id, 'user_id' => agent.id)
      expect(log['audited_changes']).to eq('role' => [0, 1]) # o painel traduz o enum
    end
  end
end
