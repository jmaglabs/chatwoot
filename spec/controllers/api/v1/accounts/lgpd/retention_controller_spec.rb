require 'rails_helper'

RSpec.describe 'LGPD retention API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:url) { "/api/v1/accounts/#{account.id}/lgpd/retention" }

  it 'shows the settings and how many contacts would be affected, without running', :aggregate_failures do
    contact = create(:contact, account: account)
    contact.update_columns(created_at: 3.years.ago, last_activity_at: 3.years.ago) # rubocop:disable Rails/SkipsModelValidations

    get url, params: { months: 48 }, headers: admin.create_new_auth_token

    expect(response.parsed_body).to include('enabled' => false, 'months' => 24, 'eligible_count' => 0, 'preview_months' => 48)
    get url, headers: admin.create_new_auth_token
    expect(response.parsed_body).to include('eligible_count' => 1, 'last_run' => nil)
    expect(contact.reload.name).not_to start_with('Contato anonimizado')
  end

  it 'saves and writes the audit log', :aggregate_failures do
    patch url, params: { enabled: true, months: 36 }, headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body).to include('enabled' => true, 'months' => 36)
    expect(account.reload.lgpd_retention_enabled).to be(true)
    audit = Audited::Audit.where(auditable: account, action: 'lgpd_retention').sole
    expect(audit.audited_changes).to eq('enabled' => [false, true], 'months' => [24, 36])
  end

  it 'refuses months out of range and agents', :aggregate_failures do
    patch url, params: { months: 2 }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_entity)

    get url, headers: create(:user, account: account, role: :agent).create_new_auth_token
    expect(response).to have_http_status(:unauthorized)
  end
end
