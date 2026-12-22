require 'rails_helper'

# Serper is simulated with WebMock: no real search, no real key, no credit spent.
# Companies, phones and sites are fictitious.
RSpec.describe 'Leads > Buscar empresas API', type: :request do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/company_search" }
  let(:places_url) { 'https://google.serper.dev/places' }
  let(:query) { 'clínicas odontológicas em Niterói' }

  def json
    response.parsed_body
  end

  def place(index, **extra)
    { title: "[TESTE] Clínica #{index}", phoneNumber: "(21) 96677-70#{index.to_s.rjust(2, '0')}", website: "https://clinica#{index}.example",
      address: "Rua #{index}, Niterói", category: 'Dentista', rating: 4.8, ratingCount: 10, cid: "cid#{index}" }.merge(extra)
  end

  def stub_places(*places, page: 1)
    stub_request(:post, places_url)
      .with(headers: { 'X-API-KEY' => 'fixture-serper-key-1234' }, body: hash_including('q' => query, 'page' => page))
      .to_return(status: 200, body: { places: places }.to_json)
  end

  def search(page: nil, user: agent)
    get path, params: { q: query, page: page }.compact, headers: user.create_new_auth_token, as: :json
  end

  def use_role(user, permissions)
    role = create(:custom_role, account: account, permissions: permissions)
    user.account_users.find_by(account: account).update!(custom_role: role)
  end

  context 'without the Serper key' do
    it 'says where to paste it and searches nothing' do
      get path, headers: agent.create_new_auth_token, as: :json
      expect(json).to eq('usage' => { 'key_present' => false, 'searches_this_month' => 0, 'monthly_limit' => nil })

      search
      expect(response).to have_http_status(:unprocessable_content)
      expect(json).to include('code' => 'no_key', 'message' => I18n.t('crm_company_search.errors.no_key'))
      expect(json['message']).to include('Serper.dev')
      expect(a_request(:post, places_url)).not_to have_been_made
    end

    it 'does not use a key that is turned off' do
      create(:crm_ai_web_search_key, account: account, provider: 'serper', api_key: 'fixture-serper-key-1234', enabled: false)

      search
      expect(json['code']).to eq('no_key')
      expect(a_request(:post, places_url)).not_to have_been_made
    end
  end

  context 'with the Serper key' do
    let!(:key) { create(:crm_ai_web_search_key, account: account, provider: 'serper', api_key: 'fixture-serper-key-1234', monthly_limit: 30) }

    it 'returns the companies with what is already a contact or blocked, and records the call' do
      create(:contact, account: account, phone_number: '+5521966777002')
      blocked = create(:contact, account: account, phone_number: '+5521966777003')
      ContactBlacklist.add!(blocked)
      blocked.destroy!
      create(:contact, account: account, additional_attributes: { 'website' => 'https://www.clinica4.example/contato' })
      stub_places(place(1), place(2), place(3), place(4, phoneNumber: nil))

      search

      expect(response).to have_http_status(:ok)
      expect(json['places'].pluck('name', 'status')).to eq([['[TESTE] Clínica 1', 'new'], ['[TESTE] Clínica 2', 'existing'],
                                                            ['[TESTE] Clínica 3', 'blacklist'], ['[TESTE] Clínica 4', 'existing']])
      expect(json['places'].first).to include('phone' => '+5521966777001', 'phone_display' => '(21) 96677-7001',
                                              'website' => 'https://clinica1.example', 'address' => 'Rua 1, Niterói',
                                              'category' => 'Dentista', 'rating' => 4.8, 'reviews' => 10)
      expect(json).to include('query' => query, 'page' => 1, 'has_more' => false)
      expect(json['usage']).to eq('key_present' => true, 'searches_this_month' => 1, 'monthly_limit' => 30)
      expect(CrmAiUsage.last).to have_attributes(feature: 'web_search', provider: 'serper', status: 'ok', source_type: 'User',
                                                 source_id: agent.id)
    end

    it 'tells apart companies on a shared site such as Instagram by the profile' do
      create(:contact, account: account, additional_attributes: { 'website' => 'https://www.instagram.com/Clinica-A/' })
      stub_places(place(1, phoneNumber: nil, website: 'https://instagram.com/clinica-b'),
                  place(2, phoneNumber: nil, website: 'https://instagram.com/clinica-a?hl=pt'),
                  place(3, phoneNumber: nil, website: 'https://m.instagram.com/clinica-a'),
                  place(4, phoneNumber: nil, website: 'https://instagram.com/'))

      search

      expect(json['places'].pluck('name', 'status')).to eq([['[TESTE] Clínica 1', 'new'], ['[TESTE] Clínica 2', 'existing'],
                                                            ['[TESTE] Clínica 3', 'existing'], ['[TESTE] Clínica 4', 'new']])
    end

    it 'loads the next page and says when there may be more' do
      stub_places(*Array.new(10) { |index| place(index + 1) }, page: 2)

      search(page: 2)

      expect(json).to include('page' => 2, 'has_more' => true)
      expect(json['places'].size).to eq(10)
      expect(key.reload.searches_this_month).to eq(1)
    end

    it 'stops at the monthly limit of the key, the same one of the Prospector' do
      key.update!(monthly_limit: 1)
      CrmAiUsage.create!(account: account, feature: 'web_search', provider: 'serper', status: 'ok', cost_cents: 0,
                         source_type: 'CrmAiTeamAgent')

      search

      expect(json).to include('code' => 'monthly_limit', 'message' => I18n.t('crm_company_search.errors.monthly_limit'))
      expect(json['usage']).to include('searches_this_month' => 1, 'monthly_limit' => 1)
      expect(a_request(:post, places_url)).not_to have_been_made
    end

    it 'says when Serper refuses the key, recording the failed call' do
      stub_request(:post, places_url).to_return(status: 403, body: '{"message":"Unauthorized"}')

      search

      expect(response).to have_http_status(:unprocessable_content)
      expect(json).to include('code' => 'invalid_key', 'message' => I18n.t('crm_company_search.errors.invalid_key'))
      expect(CrmAiUsage.last).to have_attributes(status: 'error', error_code: 'invalid_key', source_type: 'User')
      expect(key.reload.searches_this_month).to eq(0)
    end

    it 'asks for more words without calling Serper' do
      get path, params: { q: ' ab ' }, headers: agent.create_new_auth_token, as: :json

      expect(json['code']).to eq('query_too_short')
      expect(a_request(:post, places_url)).not_to have_been_made
    end
  end

  describe 'POST leads' do
    let(:leads_path) { "#{path}/leads" }

    def lead(index, **extra)
      { name: "[TESTE] Clínica #{index}", phone: "+55219667770#{index.to_s.rjust(2, '0')}", website: "https://clinica#{index}.example",
        address: "Rua #{index}, Niterói", category: 'Dentista', rating: 4.8, reviews: 10 }.merge(extra)
    end

    def create_leads(leads, user: agent)
      post leads_path, params: { query: query, leads: leads }, headers: user.create_new_auth_token, as: :json
    end

    it 'creates the chosen companies as leads, with the search as origin, and says which were left out and why' do
      create(:contact, account: account, phone_number: '+5521966777002')
      blocked = create(:contact, account: account, phone_number: '+5521966777003')
      ContactBlacklist.add!(blocked)
      blocked.destroy!
      create(:contact, account: account, additional_attributes: { 'website' => 'clinica4.example' })

      create_leads([lead(1), lead(2), lead(3), lead(4, phone: nil), lead(5, phone: nil, website: nil)])

      expect(response).to have_http_status(:ok)
      expect(json).to include('created' => 2, 'skipped' => { 'existing' => 2, 'blacklist' => 1 })
      expect(json['skipped_leads']).to eq([{ 'index' => 1, 'name' => '[TESTE] Clínica 2', 'reason' => 'existing' },
                                           { 'index' => 2, 'name' => '[TESTE] Clínica 3', 'reason' => 'blacklist' },
                                           { 'index' => 3, 'name' => '[TESTE] Clínica 4', 'reason' => 'existing' }])
      contact = Contact.find_by(account: account, phone_number: '+5521966777001')
      expect(contact).to have_attributes(contact_type: 'lead', name: '[TESTE] Clínica 1')
      expect(contact.additional_attributes).to include('website' => 'https://clinica1.example', 'address' => 'Rua 1, Niterói')
      expect(contact.additional_attributes['prospector']).to include('source' => 'Serper/Busca manual', 'query' => query)
      expect(CrmLeadMark.find_by(contact: contact))
        .to have_attributes(origin: 'prospector', origin_name: "Serper/Busca manual: #{query}", marked_by_id: agent.id)
    end

    it 'leaves out only the same profile of a shared site such as Instagram' do
      create(:contact, account: account, additional_attributes: { 'website' => 'instagram.com/clinica-a' })

      create_leads([lead(1, website: 'https://instagram.com/clinica-b'), lead(2, website: 'https://www.instagram.com/clinica-a/')])

      expect(response).to have_http_status(:ok)
      expect(json).to include('created' => 1, 'skipped' => include('existing' => 1))
      expect(json['skipped_leads']).to eq([{ 'index' => 1, 'name' => '[TESTE] Clínica 2', 'reason' => 'existing' }])
      expect(Contact.find_by(account: account, phone_number: '+5521966777001').additional_attributes['website'])
        .to eq('https://instagram.com/clinica-b')
    end

    it 'creates nothing for more than 50 companies at a time' do
      create_leads(Array.new(51) { |index| lead(index + 1) })

      expect(response).to have_http_status(:unprocessable_content)
      expect(json['code']).to eq('too_many')
      expect(Contact.where(account: account).count).to eq(0)
    end

    it 'does not call Serper or count in the monthly limit' do
      create_leads([lead(1)])

      expect(json['created']).to eq(1)
      expect(CrmAiUsage.count).to eq(0)
      expect(a_request(:post, places_url)).not_to have_been_made
    end
  end

  describe 'permissions' do
    it 'lets who only sees contacts search, but not create leads' do
      use_role(agent, %w[conversation_participating_manage contact_view])

      get path, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)

      post "#{path}/leads", params: { query: query, leads: [{ name: '[TESTE] Clínica' }] }, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
      expect(Contact.where(account: account).count).to eq(0)
    end

    it 'refuses who cannot see contacts' do
      use_role(agent, %w[conversation_manage])

      get path, params: { q: query }, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
    end

    it 'refuses while the Leads module is off' do
      account.disable_features!('crm_leads')

      get path, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:forbidden)
    end
  end
end
