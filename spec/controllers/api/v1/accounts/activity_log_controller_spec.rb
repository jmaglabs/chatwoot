require 'rails_helper'

RSpec.describe 'Activity log API', type: :request do
  let(:account) { create(:account) }
  let(:administrator) { create(:user, account: account, role: :administrator, name: 'Ana', display_name: 'Ana') }
  let(:agent) { create(:user, account: account, role: :agent, name: 'Bia', display_name: 'Bia') }
  let(:contact) { create(:contact, account: account) }

  def log(user: administrator, **params)
    get "/api/v1/accounts/#{account.id}/activity_log", headers: user.create_new_auth_token, params: params
    response.parsed_body
  end

  it 'is for administrators only' do
    get "/api/v1/accounts/#{account.id}/activity_log"
    expect(response).to have_http_status(:unauthorized)

    log(user: agent)
    expect(response).to have_http_status(:unauthorized)

    log(user: create(:user, account: create(:account), role: :administrator))
    expect(response).to have_http_status(:unauthorized)
  end

  it 'answers the rows, the period and who can be chosen' do
    note = create(:note, account: account, contact: contact, user: agent)
    ai_agent = create(:crm_ai_agent, account: account, name: 'Clara')

    body = log(type: 'sales', who: "user-#{agent.id}")

    expect(body['payload'].first).to include('id' => "contact_note-#{note.id}", 'type' => 'sales', 'kind' => 'contact_note',
                                             'actor' => { 'type' => 'person', 'id' => agent.id, 'name' => 'Bia' })
    expect(body['meta']).to include('next_cursor' => nil, 'since' => 29.days.ago.to_date.iso8601, 'until' => Date.current.iso8601)
    expect(body['meta']['authors']['people'].pluck('name')).to eq(%w[Ana Bia])
    expect(body['meta']['authors']['agents']).to eq([{ 'id' => ai_agent.id, 'name' => 'Clara' }])
  end

  it 'follows the cursor to the next page, without the choices again' do
    stub_const('ActivityLog::Timeline::PER_PAGE', 1)
    first = create(:note, account: account, contact: contact, user: agent, created_at: 2.hours.ago)
    create(:note, account: account, contact: contact, user: agent, created_at: 1.hour.ago)

    cursor = log(type: 'sales')['meta']['next_cursor']
    body = log(type: 'sales', cursor: cursor)

    expect(body['payload'].pluck('id')).to eq(["contact_note-#{first.id}"])
    expect(body['meta']).to include('next_cursor' => nil, 'authors' => nil)
  end

  it 'ignores a filter that is not one' do
    [{ type: ['sales'], who: { a: 1 } }, { cursor: ['1'], q: { a: 1 }, records: { a: 1 } }, { who: "user-#{'9' * 30}" }].each do |params|
      log(**params)
      expect(response).to have_http_status(:ok)
    end
  end

  it 'refuses a period that is wrong or over a year' do
    [{ since: '2026-13-40' }, { since: '2026-02-02', until: '2026-02-01' }, { since: '2024-01-01', until: '2026-01-01' }].each do |params|
      expect(log(**params)).to eq('error' => 'invalid_period')
      expect(response).to have_http_status(:unprocessable_entity)
    end
  end
end
