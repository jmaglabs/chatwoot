require 'rails_helper'

RSpec.describe 'Blacklist page API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:ana) { create(:contact, account: account, name: 'Ana', phone_number: '+5511987654321') }
  let(:bia) { create(:contact, account: account, name: 'Bia', email: 'bia@example.com') }
  let(:url) { "/api/v1/accounts/#{account.id}/contact_blacklist_entries" }

  before do
    ContactBlacklist.add!(ana, reason: 'Pediu por telefone', created_by: agent)
    ContactBlacklist.add!(bia)
    ContactBlacklist.add!(create(:contact))
  end

  def names(query = nil)
    get url, params: { q: query }.compact, headers: agent.create_new_auth_token
    response.parsed_body['payload'].map { |entry| entry.dig('contact', 'name') }
  end

  it 'lists who is in the blacklist of the account, newest first', :aggregate_failures do
    expect(names).to eq(%w[Bia Ana])
    expect(response.parsed_body['meta']).to include('count' => 2, 'can_remove' => false)
    expect(response.parsed_body['payload'].last).to include('reason' => 'Pediu por telefone', 'created_by_name' => agent.available_name)
  end

  it 'searches by name, phone, email and reason', :aggregate_failures do
    expect(names('ana')).to eq(['Ana'])
    expect(names('98765')).to eq(['Ana'])
    expect(names('bia@')).to eq(['Bia'])
    expect(names('telefone')).to eq(['Ana'])
    expect(names('100%')).to eq([])
  end

  it 'lets administrators remove an entry, even of a deleted contact', :aggregate_failures do
    entry = ContactBlacklistEntry.find_by(contact: ana)
    delete "#{url}/#{entry.id}", headers: agent.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)

    ana.destroy!
    expect(names).to eq(['Bia', nil])
    delete "#{url}/#{entry.id}", headers: admin.create_new_auth_token

    expect(response).to have_http_status(:ok)
    expect(ContactBlacklist.address_blocked?(account, phone: '+5511987654321')).to be(false)
  end

  it 'does not remove an entry of another account' do
    entry = ContactBlacklistEntry.where.not(account_id: account.id).first

    delete "#{url}/#{entry.id}", headers: admin.create_new_auth_token

    expect(response).to have_http_status(:not_found)
  end
end
