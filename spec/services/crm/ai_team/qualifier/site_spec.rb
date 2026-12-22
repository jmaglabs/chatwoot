require 'rails_helper'

# The sites are simulated with WebMock: nothing is fetched from the internet.
RSpec.describe Crm::AiTeam::Qualifier::Site do
  let(:html) do
    <<~HTML
      <html><head><title> Clínica Sorriso </title><meta name="description" content="Dentistas em Niterói">
      <script>alert('x')</script><style>body{}</style></head>
      <body><h1>Bem-vindo</h1><p>Implantes e   ortodontia.</p><noscript>ligue o JS</noscript></body></html>
    HTML
  end

  before do
    allow(Resolv).to receive(:getaddresses).and_call_original
    allow(Resolv).to receive(:getaddresses).with('clinica.example').and_return(['93.184.216.34'])
  end

  it 'reads the title, the description and the visible text of the page' do
    stub_request(:get, 'https://clinica.example/').to_return(status: 200, body: html, headers: { 'Content-Type' => 'text/html; charset=utf-8' })

    page = described_class.read('clinica.example')

    expect(page).to eq(url: 'https://clinica.example', title: 'Clínica Sorriso', description: 'Dentistas em Niterói',
                       text: 'Bem-vindo Implantes e ortodontia.')
  end

  it 'gives nil for a page that is not HTML, an error or a private address' do
    stub_request(:get, 'https://clinica.example/').to_return(status: 200, body: '%PDF', headers: { 'Content-Type' => 'application/pdf' })
    expect(described_class.read('https://clinica.example')).to be_nil

    stub_request(:get, 'https://clinica.example/').to_return(status: 500)
    expect(described_class.read('https://clinica.example')).to be_nil

    allow(Resolv).to receive(:getaddresses).with('intranet.example').and_return(['10.0.0.5'])
    expect(described_class.read('http://intranet.example/admin')).to be_nil
    expect(a_request(:get, /intranet\.example/)).not_to have_been_made
  end

  it 'keeps only what looks like a site address' do
    expect(described_class.url_of('clinica.example')).to eq('https://clinica.example')
    expect(described_class.url_of('http://clinica.example/sobre')).to eq('http://clinica.example/sobre')
    expect(described_class.url_of('contato@clinica.example')).to be_nil
    expect(described_class.url_of('localhost')).to be_nil
    expect(described_class.url_of('')).to be_nil
  end
end
