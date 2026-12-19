require 'rails_helper'

RSpec.describe 'API reference', type: :request do
  let(:document) { response.parsed_body }

  before do
    InstallationConfig.find_or_initialize_by(name: 'INSTALLATION_NAME').update!(value: 'Central Exemplo')
    GlobalConfig.clear_cache
  end

  after { GlobalConfig.clear_cache }

  it 'is open to everybody and runs only the files of this server' do
    get '/api-reference'

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Central Exemplo')
    expect(response.headers['Content-Security-Policy']).to include("default-src 'none'", "connect-src 'self'", "frame-ancestors 'none'")
    expect(response.headers['Referrer-Policy']).to eq('no-referrer')
  end

  it 'publishes the routes in Portuguese, with the name and the address of the installation' do
    with_modified_env(FRONTEND_URL: 'https://atendimento.exemplo.com.br') { get '/api-reference/openapi.json' }

    expect(response).to have_http_status(:ok)
    expect(document['info']['title']).to eq('API Central Exemplo')
    expect(document['servers']).to eq([{ 'url' => 'https://atendimento.exemplo.com.br' }])
    expect(document['x-guides'].pluck('title')).to include('Autenticação')
    expect(document.dig('paths', '/api/v1/accounts/{account_id}/crm/funnels', 'get')).to include('x-new' => true, 'x-module' => 'crm_funnels')
    texts = document.slice('info', 'tags', 'x-guides').to_json + document['paths'].values.to_json
    expect(texts.scan(/(?<![\w.-])Chatwoot(?![\w-])/)).to eq([])
  end

  it 'leaves out the routes of features this installation does not have' do
    get '/api-reference/openapi.json'

    routes = ApiReference::Routes.signatures
    published = document['paths'].flat_map { |path, item| item.slice(*ApiReference::Document::METHODS).keys.map { |verb| [verb, path] } }
    expect(published.map { |verb, path| ApiReference::Routes.signature(verb, path) }.to_set).to be_subset(routes)
    expect(document['tags'].pluck('name').grep(/captain|sla|custom role/i)).to eq([])
  end

  it 'downloads the OpenAPI file, and answers 304 when nothing changed' do
    get '/api-reference/openapi.json', params: { download: 1 }
    expect(response.headers['Content-Disposition']).to include('openapi.json')

    get '/api-reference/openapi.json', headers: { 'If-None-Match' => response.headers['ETag'] }
    expect(response).to have_http_status(:not_modified)
  end
end
