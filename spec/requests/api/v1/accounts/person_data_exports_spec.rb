require 'rails_helper'

# Dados de uma pessoa (LGPD): só administrador, arquivo por 7 dias, e a auditoria
# guarda quem pediu e quem baixou sem os dados pessoais.
RSpec.describe 'Person data exports', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:headers) { admin.create_new_auth_token }
  let(:path) { "/api/v1/accounts/#{account.id}/data_exports" }
  let(:contact) { create(:contact, account: account, name: 'Ana Fictícia', email: 'ana.ficticia@example.com', phone_number: '+5511900000001') }
  let(:body) { { data_type: 'person', contact_id: contact.id, time_zone: 'America/Sao_Paulo' } }
  let(:person_audits) do
    Audited::Audit.where(associated_type: 'Account', associated_id: account.id, action: %w[person_export person_export_download])
  end

  def create_export
    post path, params: body, headers: headers, as: :json
    account.data_exports.last
  end

  def finished_export(**attributes)
    account.data_exports.create!({ initiated_by: admin, data_type: 'person', name: 'Dados', status: :completed, completed_at: Time.current,
                                   export_options: { contact_id: contact.id, include_internal: true, time_zone: 'UTC' },
                                   export_file: { io: StringIO.new('zip'), filename: 'dados.zip' } }.merge(attributes))
  end

  it 'queues the export of one contact and keeps only the contact ID', :aggregate_failures do
    expect { create_export }.to have_enqueued_job(DataExports::PersonJob)
    expect(response).to have_http_status(:ok)
    expect(response).to conform_schema(200)
    expect(response.parsed_body).to include('data_type' => 'person', 'file_format' => 'zip', 'can_rerun' => false)
    expect(response.body).not_to match(/Fictícia|ficticia@|900000001/)
    expect(account.data_exports.sole.export_options).to eq('contact_id' => contact.id, 'include_internal' => true, 'time_zone' => 'America/Sao_Paulo')
  end

  it 'records who asked and who downloaded without personal data', :aggregate_failures do
    create_export
    export = finished_export
    get "#{path}/#{export.id}/download", headers: headers, as: :json
    expect(response.parsed_body['download_url']).to be_present

    expect(person_audits.order(:id).pluck(:action)).to eq(%w[person_export person_export_download])
    expect(person_audits.map(&:user)).to all(eq(admin))
    expect(person_audits.pluck(:auditable_type, :auditable_id).uniq).to eq([['Contact', contact.id]])
    expect(person_audits.last.audited_changes).to eq('export_id' => export.id, 'include_internal' => true)
    expect(person_audits.map(&:to_json).join).not_to match(/Fictícia|ficticia@|900000001/)
  end

  it 'keeps the finished file for 7 days', :aggregate_failures do
    export = finished_export(completed_at: 6.days.ago)
    get "#{path}/#{export.id}", headers: headers, as: :json
    expect(Time.zone.parse(response.parsed_body['expires_at'])).to be_within(1.second).of(export.completed_at + 7.days)
    expect(response.parsed_body['downloadable']).to be(true)

    export.update!(completed_at: 8.days.ago)
    get "#{path}/#{export.id}/download", headers: headers, as: :json
    expect(response).to have_http_status(:not_found)
    expect(person_audits).to be_empty
  end

  it 'lets an administrator retry a failed export and records it', :aggregate_failures do
    account.disable_features!('reports')
    export = finished_export(status: :failed, export_file: nil)
    expect { post "#{path}/#{export.id}/retry", headers: headers, as: :json }.to have_enqueued_job(DataExports::PersonJob)
    expect(response).to have_http_status(:ok)
    expect(person_audits.sole.action).to eq('person_export')
  end

  it 'refuses a contact of another account', :aggregate_failures do
    post path, params: body.merge(contact_id: create(:contact).id), headers: headers, as: :json
    expect(response).to have_http_status(:unprocessable_content)
    expect(account.data_exports).to be_empty
    expect(person_audits).to be_empty
  end

  it 'blocks and hides the export from agents, even with access to the contact', :aggregate_failures do
    agent_headers = create(:user, account: account, role: :agent).create_new_auth_token
    export = finished_export
    post path, params: body, headers: agent_headers, as: :json
    expect(response).to have_http_status(:unauthorized)
    ['', '/download'].each do |action|
      get "#{path}/#{export.id}#{action}", headers: agent_headers, as: :json
      expect(response.status).to be_in([401, 404])
    end
    get path, headers: agent_headers, as: :json
    expect(response.body).not_to include('person')
    expect(account.data_exports.count).to eq(1)
  end

  it 'does not open the export of another account' do
    other = create(:user, account: create(:account), role: :administrator)
    get "#{path}/#{finished_export.id}/download", headers: other.create_new_auth_token, as: :json
    expect(response.status).to be_in([401, 404])
  end
end
