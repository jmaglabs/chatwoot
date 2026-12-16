require 'rails_helper'

RSpec.describe 'Leads list', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/contacts" }
  let(:headers) { agent.create_new_auth_token }
  let(:rule) { create(:crm_lead_rule, account: account, name: 'Anúncios') }
  # No e-mail, phone or identifier: the contacts page hides it, the leads page must not.
  let!(:newer) { create(:contact, account: account, name: 'Bia Lead') }
  let!(:older) { create(:contact, account: account, name: 'Caio Lead', email: 'caio@example.com') }

  before do
    create(:contact, account: account, name: 'Dora Contato', email: 'dora@example.com')
    unmarked = create(:contact, account: account, name: 'Edu Lead', email: 'edu@example.com')
    create(:crm_lead_mark, account: account, contact: unmarked, active: false)
    create(:crm_lead_mark, account: account, contact: newer, origin: 'rule', rule: rule, origin_name: 'Anúncios', marked_at: 1.hour.ago)
    create(:crm_lead_mark, account: account, contact: older, marked_by: agent, marked_at: 2.days.ago)
    create(:crm_lead_mark)
  end

  it 'lists only the leads, newest mark first, with origin and date' do
    get path, params: { leads: true, sort: '-lead_marked_at' }, headers: headers

    body = response.parsed_body
    expect(body['payload'].pluck('id')).to eq([newer.id, older.id])
    expect(body['meta']['count']).to eq(2)
    expect(body['payload'].first['lead_mark']).to include('origin' => 'rule', 'origin_name' => 'Anúncios', 'marked_at' => be_present)
    expect(body['payload'].second['lead_mark']).to include('origin' => 'manual', 'origin_name' => agent.available_name)

    get path, params: { leads: true, sort: 'name' }, headers: headers
    expect(response.parsed_body['payload'].pluck('id')).to eq([newer.id, older.id])
  end

  it 'searches only the leads' do
    get "#{path}/search", params: { leads: true, q: 'lead', sort: 'lead_marked_at' }, headers: headers

    expect(response.parsed_body['payload'].pluck('id')).to eq([older.id, newer.id])
  end

  it 'filters only the leads' do
    filter = { attribute_key: 'name', filter_operator: 'contains', values: ['lead'], query_operator: nil }

    post "#{path}/filter?leads=true&sort=-lead_marked_at", params: { payload: [filter] }, headers: headers, as: :json

    expect(response.parsed_body['payload'].pluck('id')).to eq([newer.id, older.id])
    expect(response.parsed_body['payload'].first['lead_mark']).to be_present
  end

  it 'keeps the contacts list as it was' do
    get path, params: { sort: 'name' }, headers: headers

    expect(response.parsed_body['payload'].pluck('name')).to eq(['Caio Lead', 'Dora Contato', 'Edu Lead'])
    expect(response.parsed_body['payload'].first).not_to have_key('lead_mark')
  end
end
