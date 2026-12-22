require 'rails_helper'

# Serper is simulated with WebMock: no real search, no real key, no credit spent.
RSpec.describe Crm::AiTeam::Agents::Prospector do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:user) { create(:user, account: account, role: :administrator) }
  let(:places_url) { 'https://google.serper.dev/places' }
  let(:question) { 'Ache 3 clínicas odontológicas em Niterói com telefone' }

  def place(index, **extra)
    { title: "[TESTE] Clínica #{index}", phoneNumber: "(21) 96677-70#{index.to_s.rjust(2, '0')}", website: "https://clinica#{index}.example",
      address: "Rua #{index}, Niterói", category: 'Dentista', rating: 4.8, ratingCount: 10, cid: "cid#{index}" }.merge(extra)
  end

  def stub_places(*places, page: 1)
    stub_request(:post, places_url)
      .with(headers: { 'X-API-KEY' => 'fixture-serper-key-1234' }, body: hash_including('page' => page, 'gl' => 'br'))
      .to_return(status: 200, body: { places: places }.to_json)
  end

  def answer(text = question)
    described_class.new(account: account, user: user).answer(text, history: [])
  end

  context 'without the Serper key' do
    it 'says where to paste it and searches nothing' do
      reply = answer

      expect(reply).to have_attributes(status: 'blocked', error_code: 'no_key')
      expect(reply.content).to eq(I18n.t('crm_ai_team.prospector.blocked.no_key'))
      expect(reply.actions).to eq([{ type: 'link', label: I18n.t('crm_ai_team.prospector.actions.open_settings'), route: 'settings_ai' }])
      expect(a_request(:post, places_url)).not_to have_been_made
    end
  end

  context 'with the Serper key' do
    let!(:key) { create(:crm_ai_web_search_key, account: account, provider: 'serper', api_key: 'fixture-serper-key-1234') }

    it 'proposes the companies found, leaving out contacts, the block list and those without phone' do
      create(:contact, account: account, phone_number: '+5521966777002')
      blocked = create(:contact, account: account, phone_number: '+5521966777003')
      ContactBlacklist.add!(blocked)
      blocked.destroy!
      stub_places(place(1), place(2), place(3), place(4, phoneNumber: nil), place(5), place(1), place(6))

      reply = answer

      expect(reply).to have_attributes(status: 'ok', activity_kind: 'proposal', activity_status: 'proposed')
      expect(reply.payload[:leads].pluck(:name)).to eq(['[TESTE] Clínica 1', '[TESTE] Clínica 5', '[TESTE] Clínica 6'])
      expect(reply.payload[:leads].first).to include(phone: '+5521966777001', website: 'https://clinica1.example')
      expect(reply.payload).to include(query: 'clínicas odontológicas em Niterói', count: 3)
      expect(reply.payload[:skipped]).to eq('existing' => 1, 'blacklist' => 1, 'no_phone' => 1, 'repeated' => 1)
      expect(reply.actions.pluck(:type)).to eq(%w[approve list reject])
      expect(reply.content).to include('Clínica 1').and include('Serper/Prospector')
    end

    it 'creates nothing on "Só sugere" and records the Serper call' do
      stub_places(place(1), place(2))

      answer

      expect(Contact.where(account: account).count).to eq(0)
      expect(CrmAiUsage.where(account: account, feature: 'web_search', provider: 'serper', status: 'ok').count).to eq(1)
    end

    it 'goes to the next page until it has enough' do
      stub_places(*Array.new(10) { |index| place(index + 1, phoneNumber: nil) })
      stub_places(place(20), page: 2)

      reply = answer

      expect(reply.payload[:leads].pluck(:name)).to eq(['[TESTE] Clínica 20'])
      expect(reply.payload[:skipped]).to eq('no_phone' => 10)
      expect(a_request(:post, places_url)).to have_been_made.twice
    end

    it 'stops at the monthly limit of the key' do
      key.update!(monthly_limit: 1)
      CrmAiUsage.create!(account: account, feature: 'web_search', provider: 'serper', status: 'ok', cost_cents: 0)

      expect(answer).to have_attributes(status: 'blocked', error_code: 'monthly_limit')
    end

    it 'says when Serper refuses the key' do
      stub_request(:post, places_url).to_return(status: 403, body: '{"message":"Unauthorized"}')

      expect(answer).to have_attributes(status: 'error', error_code: 'invalid_key')
      expect(CrmAiUsage.last).to have_attributes(status: 'error', error_code: 'invalid_key', source_type: 'CrmAiTeamAgent')
    end

    it 'creates the leads alone when the autonomy and the limits allow, sending nothing' do
      CrmAiTeamAgent.create!(account: account, kind: 'prospector', autonomy: 'auto', daily_limit: 5, monthly_limit: 10)
      stub_places(place(1), place(2))

      reply = answer

      expect(reply).to have_attributes(activity_kind: 'action', activity_status: 'done')
      expect(reply.result['created']).to eq(2)
      lead = Contact.find_by(account: account, phone_number: '+5521966777001')
      expect(lead).to have_attributes(contact_type: 'lead', name: '[TESTE] Clínica 1')
      expect(lead.additional_attributes['prospector']).to include('source' => 'Serper/Prospector', 'query' => 'clínicas odontológicas em Niterói')
      expect(CrmLeadMark.find_by(contact: lead))
        .to have_attributes(origin: 'prospector', origin_name: 'Serper/Prospector: clínicas odontológicas em Niterói')
      expect(Message.count).to eq(0)
    end

    it 'does not count in its limits the leads a person created in Leads > Buscar empresas' do
      CrmAiTeamAgent.create!(account: account, kind: 'prospector', autonomy: 'auto', daily_limit: 2)
      Crm::AiTeam::Prospector::Leads.new(account, query: 'dentistas', leads: [{ name: '[TESTE] Outra', phone: '+5521966777090' }],
                                         origin: 'Serper/Busca manual', user: user).create
      stub_places(place(1), place(2))

      expect(answer).to have_attributes(activity_kind: 'action', activity_status: 'done')
    end

    it 'proposes instead when the leads would pass the daily limit' do
      CrmAiTeamAgent.create!(account: account, kind: 'prospector', autonomy: 'auto', daily_limit: 1)
      stub_places(place(1), place(2))

      expect(answer).to have_attributes(activity_kind: 'proposal', activity_status: 'proposed')
      expect(Contact.where(account: account).count).to eq(0)
    end
  end
end
