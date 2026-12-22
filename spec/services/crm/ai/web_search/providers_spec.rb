require 'rails_helper'

# Every call is simulated with WebMock: no real service is reached and no real key is used.
RSpec.describe Crm::Ai::WebSearch::Provider do
  let(:key) { 'fixture-web-key-1234' }

  describe Crm::Ai::WebSearch::Tavily do
    subject(:service) { described_class.new(key) }

    it 'searches with the key in the header and returns the results' do
      stub = stub_request(:post, 'https://api.tavily.com/search')
             .with(headers: { 'Authorization' => "Bearer #{key}" }, body: hash_including('query' => 'horário do metrô', 'max_results' => 3))
             .to_return(status: 200, body: { results: [{ title: 'Metrô', url: 'https://metro.example/horario', content: 'Abre às 4h40' }] }.to_json)

      results = service.search('horário do metrô', limit: 3)

      expect(stub).to have_been_requested
      expect(results.map(&:to_h)).to eq([{ title: 'Metrô', url: 'https://metro.example/horario', snippet: 'Abre às 4h40' }])
    end

    it 'reads a page' do
      stub_request(:post, 'https://api.tavily.com/extract')
        .with(body: hash_including('urls' => ['https://metro.example/horario']))
        .to_return(status: 200, body: { results: [{ url: 'https://metro.example/horario', raw_content: 'Texto da página' }] }.to_json)

      expect(service.read('https://metro.example/horario')).to have_attributes(text: 'Texto da página', url: 'https://metro.example/horario')
    end

    it 'says when a page could not be read' do
      stub_request(:post, 'https://api.tavily.com/extract')
        .to_return(status: 200, body: { results: [], failed_results: [{ url: 'https://x.example' }] }.to_json)

      expect { service.read('https://x.example') }.to raise_error(Crm::Ai::WebSearch::Provider::Error) { |error| expect(error.code).to eq('no_page') }
    end

    it 'turns the answers of the service into error codes' do
      { 401 => 'invalid_key', 402 => 'no_credits', 429 => 'rate_limited', 500 => 'unavailable' }.each do |status, code|
        stub_request(:post, 'https://api.tavily.com/search').to_return(status: status, body: '{}')

        expect(service.test_connection).to eq(code)
      end
    end

    it 'reports a timeout and an answer that is not JSON' do
      stub_request(:post, 'https://api.tavily.com/search').to_timeout
      expect(service.test_connection).to eq('timeout')

      stub_request(:post, 'https://api.tavily.com/search').to_return(status: 200, body: '<html>')
      expect(service.test_connection).to eq('bad_answer')
    end

    it 'tests the connection with the smallest search' do
      stub_request(:post, 'https://api.tavily.com/search').to_return(status: 200, body: { results: [] }.to_json)

      expect(service.test_connection).to be_nil
    end
  end

  describe Crm::Ai::WebSearch::Firecrawl do
    subject(:service) { described_class.new(key) }

    it 'searches and reads a page' do
      stub_request(:post, 'https://api.firecrawl.dev/v2/search')
        .with(headers: { 'Authorization' => "Bearer #{key}" }, body: hash_including('query' => 'feriado', 'limit' => 2))
        .to_return(status: 200, body: { success: true,
                                        data: { web: [{ title: 'Feriados', url: 'https://f.example', description: 'Lista' }] } }.to_json)
      stub_request(:post, 'https://api.firecrawl.dev/v2/scrape')
        .with(body: hash_including('url' => 'https://f.example'))
        .to_return(status: 200, body: { success: true,
                                        data: { markdown: '# Feriados', metadata: { title: 'Feriados', sourceURL: 'https://f.example' } } }.to_json)

      expect(service.search('feriado', limit: 2).first).to have_attributes(title: 'Feriados', snippet: 'Lista')
      expect(service.read('https://f.example')).to have_attributes(title: 'Feriados', text: '# Feriados')
    end

    it 'reports a wrong key' do
      stub_request(:post, 'https://api.firecrawl.dev/v2/search').to_return(status: 401, body: '{"success":false}')

      expect(service.test_connection).to eq('invalid_key')
    end
  end

  describe Crm::Ai::WebSearch::Brave do
    subject(:service) { described_class.new(key) }

    it 'searches with its own header' do
      stub_request(:get, 'https://api.search.brave.com/res/v1/web/search')
        .with(query: hash_including('q' => 'cinema'), headers: { 'X-Subscription-Token' => key })
        .to_return(status: 200, body: { web: { results: [{ title: 'Cinema', url: 'https://c.example', description: 'Sessões' }] } }.to_json)

      expect(service.search('cinema', limit: 5).first).to have_attributes(url: 'https://c.example')
      expect(described_class.reads_pages?).to be(false)
    end

    it 'reads its answer to a wrong key' do
      stub_request(:get, /api.search.brave.com/).to_return(status: 422, body: { error: { code: 'SUBSCRIPTION_TOKEN_INVALID' } }.to_json)

      expect(service.test_connection).to eq('invalid_key')
    end
  end

  describe Crm::Ai::WebSearch::Exa do
    subject(:service) { described_class.new(key) }

    it 'searches and reads with the key in its header' do
      stub_request(:post, 'https://api.exa.ai/search')
        .with(headers: { 'x-api-key' => key })
        .to_return(status: 200, body: { results: [{ title: 'Exa', url: 'https://e.example', highlights: ['Trecho'] }] }.to_json)
      stub_request(:post, 'https://api.exa.ai/contents')
        .to_return(status: 200, body: { results: [{ title: 'Exa', url: 'https://e.example', text: 'Texto' }] }.to_json)

      expect(service.search('exa', limit: 1).first).to have_attributes(snippet: 'Trecho')
      expect(service.read('https://e.example')).to have_attributes(text: 'Texto')
    end
  end

  describe Crm::Ai::WebSearch::Serpapi do
    subject(:service) { described_class.new(key) }

    it 'searches Google results' do
      stub_request(:get, 'https://serpapi.com/search.json')
        .with(query: hash_including('engine' => 'google', 'q' => 'praia', 'api_key' => key))
        .to_return(status: 200, body: { organic_results: [{ title: 'Praia', link: 'https://p.example', snippet: 'Mar' }] }.to_json)

      expect(service.search('praia', limit: 3).first).to have_attributes(url: 'https://p.example', snippet: 'Mar')
    end

    it 'tests the key with the free account call' do
      stub = stub_request(:get, 'https://serpapi.com/account.json').with(query: { 'api_key' => key }).to_return(status: 200, body: '{}')

      expect(service.test_connection).to be_nil
      expect(stub).to have_been_requested
    end
  end

  describe Crm::Ai::WebSearch::Serper do
    subject(:service) { described_class.new(key) }

    it 'searches Google results from Brazil with the key in the header' do
      stub_request(:post, 'https://google.serper.dev/search')
        .with(headers: { 'X-API-KEY' => key }, body: hash_including('q' => 'praia', 'gl' => 'br', 'hl' => 'pt-br'))
        .to_return(status: 200, body: { organic: [{ title: 'Praia', link: 'https://p.example', snippet: 'Mar' }] }.to_json)

      expect(service.search('praia', limit: 3).first).to have_attributes(url: 'https://p.example', snippet: 'Mar')
    end

    it 'reads companies of Google Maps and keeps only real web addresses' do
      places = [{ title: ' [TESTE] Clínica Sorriso ', phoneNumber: '(21) 2222-3333', website: 'https://sorriso.example',
                  address: 'Rua A, 1 - Niterói', category: 'Dentista', rating: 4.8, ratingCount: 31, cid: '123' },
                { title: '[TESTE] Sem site', website: 'javascript:alert(1)' }, { title: '' }]
      stub_request(:post, 'https://google.serper.dev/places')
        .with(headers: { 'X-API-KEY' => key }, body: hash_including('q' => 'dentistas em Niterói', 'page' => 2))
        .to_return(status: 200, body: { places: places }.to_json)

      found = service.places('dentistas em Niterói', page: 2)

      expect(found.size).to eq(2)
      expect(found.first).to have_attributes(name: '[TESTE] Clínica Sorriso', phone: '(21) 2222-3333', website: 'https://sorriso.example',
                                             category: 'Dentista', rating: 4.8, reviews: 31)
      expect(found.last.website).to be_nil
    end

    it 'drops tracked Google links and unwraps a Google link that carries the site' do
      places = [{ title: '[TESTE] Anúncio', website: 'https://www.google.com/goto?url=CAESXAHEIkXX' },
                { title: '[TESTE] Com redirecionamento', website: 'https://www.google.com/url?q=https://sorriso.example/&sa=U' },
                { title: '[TESTE] Volta ao Google', website: 'https://www.google.com.br/url?q=https://maps.google.com/x' }]
      stub_request(:post, 'https://google.serper.dev/places').to_return(status: 200, body: { places: places }.to_json)

      expect(service.places('dentistas').map(&:website)).to eq([nil, 'https://sorriso.example/', nil])
    end

    it 'tells when the plan has no credits left' do
      stub_request(:post, 'https://google.serper.dev/search').to_return(status: 400, body: { message: 'Not enough credits' }.to_json)

      expect(service.test_connection).to eq('no_credits')
    end
  end
end
