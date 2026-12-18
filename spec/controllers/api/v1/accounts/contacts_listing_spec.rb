require 'rails_helper'

# The list shared by Contacts, Leads and Companies: situation, totals and pages.
RSpec.describe 'Contacts and companies listing', type: :request do
  let(:account) { create(:account) }
  let(:headers) { create(:user, account: account, role: :agent).create_new_auth_token }

  def list(path, params = {})
    get "/api/v1/accounts/#{account.id}/#{path}", params: params, headers: headers
    response.parsed_body
  end

  describe 'contacts' do
    before do
      create_list(:contact, 4, :with_email, account: account, last_activity_at: 1.day.ago, name: 'Mesmo nome')
      create(:contact, :with_email, account: account, last_activity_at: nil).add_labels(['vip'])
      create(:contact, :with_email, last_activity_at: 1.day.ago)
    end

    it 'has a total that matches the pages, without repeated nor missing contacts' do
      pages = (1..2).map { |page| list('contacts', situation: 'active', per_page: 3, page: page, sort: 'name') }

      expect(pages.map { |page| page.dig('meta', 'count') }).to eq([4, 4])
      expect(pages.map { |page| page['payload'].size }).to eq([3, 1])
      expect(pages.flat_map { |page| page['payload'].pluck('id') }.uniq.size).to eq(4)
    end

    it 'says the situation and the labels of each contact' do
      contact = list('contacts', situation: 'inactive')['payload'].sole

      expect(contact['situations']).to eq('online' => 'online', 'offline' => 'inactive')
      expect(contact['labels']).to eq(['vip'])
    end

    it 'limits the page size and keeps the default one' do
      stub_const('SituationListing::MAX_PER_PAGE', 2)
      expect(list('contacts', per_page: 500)['payload'].size).to eq(2)
      expect(list('contacts')['payload'].size).to eq(5)
    end

    it 'refuses an unknown situation' do
      list('contacts', situation: 'maybe')
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'joins advanced filters, search and situation' do
      payload = [{ attribute_key: 'name', filter_operator: 'contains', values: ['Mesmo'], query_operator: nil }]
      post "/api/v1/accounts/#{account.id}/contacts/filter", params: { payload: payload, situation: 'inactive' }, headers: headers, as: :json
      expect(response.parsed_body.dig('meta', 'count')).to eq(0)
      post "/api/v1/accounts/#{account.id}/contacts/filter", params: { payload: payload, situation: 'active', q: 'nome' }, headers: headers, as: :json
      expect(response.parsed_body.dig('meta', 'count')).to eq(4)
    end
  end

  describe 'companies' do
    it 'joins search and situation with the total' do
      account.enable_features!('companies')
      create(:company, account: account, name: 'Padaria Um', last_activity_at: 1.day.ago)
      create(:company, account: account, name: 'Padaria Dois', last_activity_at: nil)
      create(:company, account: account, name: 'Oficina', last_activity_at: 1.day.ago)

      body = list('companies', q: 'padaria', situation: 'active')
      expect(body['payload'].pluck('name', 'situation')).to eq([['Padaria Um', 'active']])
      expect(body.dig('meta', 'total_count')).to eq(1)
    end
  end
end
