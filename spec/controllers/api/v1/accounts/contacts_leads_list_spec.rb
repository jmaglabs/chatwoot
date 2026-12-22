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

  describe 'status and temperature' do
    before do
      newer.crm_lead_mark.change_temperature!('hot')
      older.crm_lead_mark.change_status!('customer')
    end

    def json
      response.parsed_body
    end

    def list(**params)
      get path, params: { leads: true, sort: 'name', **params }, headers: headers
      json['payload']&.pluck('id')
    end

    it 'narrows the list and counts every tab with the same search' do
      expect(list(lead_status: 'open')).to eq([newer.id])
      expect(json['meta']).to include(
        'count' => 1, 'lead_counts' => { 'open' => 1, 'hot' => 1, 'warm' => 0, 'cold' => 0, 'customer' => 1, 'lost' => 0,
                                         'overdue' => 0 }
      )
      expect(list(lead_status: 'customer')).to eq([older.id])
      expect(list(lead_status: 'open', lead_temperature: 'none')).to be_empty
      list(q: 'caio')
      expect(json.dig('meta', 'lead_counts')).to include('open' => 0, 'customer' => 1)
    end

    it 'refuses values that do not exist' do
      list(lead_status: 'maybe')
      expect(response).to have_http_status(:unprocessable_entity)
      list(lead_origin: 'fax')
      expect(response).to have_http_status(:unprocessable_entity)
      list(lead_next_step: 'someday')
      expect(response).to have_http_status(:unprocessable_entity)
    end

    context 'with next steps' do
      let!(:scheduled) { create(:contact, account: account, name: 'Fábio Lead') }

      before do
        newer.crm_lead_mark.update!(next_step_at: 1.day.ago)
        older.crm_lead_mark.update!(next_step_at: 2.days.ago)
        create(:crm_lead_mark, account: account, contact: scheduled, origin: 'prospector', next_step_at: 1.day.from_now)
      end

      it 'narrows by next step and counts the late open leads' do
        expect(list(lead_next_step: 'overdue')).to eq([newer.id])
        expect(json.dig('meta', 'lead_counts')).to include('open' => 1, 'overdue' => 1)
        expect(list(lead_next_step: 'scheduled')).to eq([scheduled.id])
        expect(list(lead_next_step: 'none')).to be_empty
      end

      it 'narrows by origin and sorts by the next step' do
        expect(list(lead_origin: 'prospector')).to eq([scheduled.id])
        expect(json.dig('meta', 'lead_counts')).to include('open' => 1, 'overdue' => 0, 'customer' => 0)
        expect(list(lead_origin: 'rule', lead_next_step: 'overdue')).to eq([newer.id])
        expect(list(sort: 'lead_next_step_at')).to eq([older.id, newer.id, scheduled.id])
      end
    end

    it 'shows the owner and adds up only the open cards of the funnels the person can see' do
      CrmContactOwner.create!(account: account, contact: newer, user: agent)
      mine = create(:crm_funnel, :with_stages, account: account)
      create(:crm_funnel_member, funnel: mine, user: agent)
      create(:crm_task, funnel: mine, contact: newer, value_cents: 1500)
      create(:crm_task, funnel: mine, stage: mine.stages.lost.first, contact: newer, value_cents: 700)
      create(:crm_task, funnel: create(:crm_funnel, :with_stages, account: account), contact: newer, value_cents: 90_000)

      list(lead_temperature: 'hot')
      expect(json['payload'].first['lead_mark']).to include('status' => 'new', 'temperature' => 'hot', 'open_value_cents' => 1500,
                                                            'owner' => { 'id' => agent.id, 'available_name' => agent.available_name })
    end
  end

  it 'keeps the contacts list as it was' do
    get path, params: { sort: 'name' }, headers: headers

    expect(response.parsed_body['payload'].pluck('name')).to eq(['Caio Lead', 'Dora Contato', 'Edu Lead'])
    expect(response.parsed_body['payload'].first).not_to have_key('lead_mark')
  end
end
