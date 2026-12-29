require 'rails_helper'

RSpec.describe 'CRM AI audit API', type: :request do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_audit" }

  it 'shows the settings off by default, with the example criteria and a cost estimate' do
    get path, headers: admin.create_new_auth_token

    expect(response).to have_http_status(:ok)
    body = response.parsed_body
    expect(body['setting']).to include('enabled' => false, 'run_at' => '23:00', 'audience' => 'both')
    expect(body['criteria'].pick('name')).to eq('Cordialidade')
    expect(body['estimate']).to include('basis' => 'price', 'reviews_per_day' => 0, 'daily_cents' => 0.0)
    expect(body['estimate']).to include('max_daily_cents' => nil)
    expect(body['estimate']['per_review_cents']).to be > 0
    expect(body['timezone']).to eq('America/Sao_Paulo')
  end

  it 'says why the last round stopped' do
    create(:crm_ai_background_run, account: account, kind: 'daily_audit', details: { 'stopped' => 1, 'stopped_payment_required' => 1 })

    get path, headers: admin.create_new_auth_token

    expect(response.parsed_body['last_run']).to include('status' => 'ok', 'stopped' => 'payment_required', 'error_code' => nil)
  end

  it 'keeps which conversations to rate, by status' do
    get path, headers: admin.create_new_auth_token
    expect(response.parsed_body['setting']['conversation_statuses']).to eq(%w[resolved snoozed])

    patch path, params: { crm_ai_audit: { conversation_statuses: %w[resolved open] } }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['setting']['conversation_statuses']).to eq(%w[resolved open])

    [[], ['closed']].each do |statuses|
      patch path, params: { crm_ai_audit: { conversation_statuses: statuses } }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
    end
    expect(CrmAiAuditSetting.for(account).conversation_statuses).to eq(%w[resolved open])
  end

  it 'lets only administrators change it' do
    patch path, params: { crm_ai_audit: { enabled: true, run_at: '22:30', share_with_agents: true } },
                headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(CrmAiAuditSetting.for(account)).to have_attributes(enabled: true, run_at: '22:30', share_with_agents: true)
    # How many conversations is the one limit of the Curador e Auditor.
    expect(response.parsed_body['setting']).not_to have_key('daily_limit')

    patch path, params: { crm_ai_audit: { run_at: '25:00' } }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_entity)

    [path, "#{path}/report", "#{path}/evolution"].each do |url|
      get url, headers: agent.create_new_auth_token
      expect(response).to have_http_status(:unauthorized)
    end
  end

  it 'gives the report of the latest day and the evolution' do
    CrmAiAuditSetting.for!(account)
    create(:crm_ai_audit_review, account: account, report_date: Date.new(2026, 12, 18), score: 7)

    get "#{path}/report", headers: admin.create_new_auth_token
    expect(response.parsed_body).to include('date' => '2026-12-18', 'overall' => 7.0)

    get "#{path}/evolution", params: { days: 90 }, headers: admin.create_new_auth_token
    expect(response).to have_http_status(:ok)
  end

  it 'shows an attendant only their own summary, and only when the administrator shares it' do
    CrmAiAuditSetting.for!(account)
    create(:crm_ai_audit_review, account: account, report_date: Date.new(2026, 12, 18), agent_id: agent.id, score: 6)
    create(:crm_ai_audit_review, account: account, report_date: Date.new(2026, 12, 18), agent_id: admin.id, score: 9)

    get "#{path}/my_summary", headers: agent.create_new_auth_token
    expect(response.parsed_body).to eq('shared' => false)

    CrmAiAuditSetting.for(account).update!(share_with_agents: true)
    get "#{path}/my_summary", params: { check: 1 }, headers: agent.create_new_auth_token
    expect(response.parsed_body).to eq('shared' => true)

    get "#{path}/my_summary", headers: agent.create_new_auth_token
    body = response.parsed_body
    expect(body).to include('shared' => true, 'overall' => 6.0)
    expect(body['agents'].pluck('id')).to eq([agent.id])
    expect(body).not_to have_key('low')
  end

  it 'adds, changes and removes criteria' do
    criteria_path = "/api/v1/accounts/#{account.id}/crm/ai_audit_criteria"
    post criteria_path, params: { crm_ai_audit_criterion: { name: 'Confirmou o pedido', scale: 'yes_no', weight: 3 } },
                        headers: admin.create_new_auth_token, as: :json
    criterion = CrmAiAuditCriterion.find(response.parsed_body['id'])
    expect(criterion).to have_attributes(name: 'Confirmou o pedido', scale: 'yes_no', weight: 3, position: 5)

    patch "#{criteria_path}/#{criterion.id}", params: { crm_ai_audit_criterion: { active: false } }, headers: admin.create_new_auth_token,
                                              as: :json
    expect(criterion.reload.active).to be(false)

    delete "#{criteria_path}/#{criterion.id}", headers: admin.create_new_auth_token
    expect(response).to have_http_status(:no_content)

    post criteria_path, params: { crm_ai_audit_criterion: { name: 'X' } }, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
  end
end
