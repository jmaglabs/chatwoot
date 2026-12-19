require 'rails_helper'

RSpec.describe Crm::AiTools::HttpRequest do
  include_context 'with CRM AI account key encryption'

  def tool(**attributes)
    build(:crm_ai_tool, **attributes).tap(&:valid?)
  end

  let(:search) do
    tool(url: 'https://api.example.com/clients/{{cpf}}?source=chat',
         parameters: [{ 'name' => 'cpf', 'type' => 'string', 'required' => true },
                      { 'name' => 'page', 'type' => 'integer' }, { 'name' => 'active', 'type' => 'boolean' }])
  end

  it 'puts the values in the path, URL-encoded, and the other arguments in the query' do
    request = described_class.new(search, cpf: '123/../x y', page: '2', active: 'false', other: 'ignored')

    expect(request.arguments).to eq('cpf' => '123/../x y', 'page' => 2, 'active' => false)
    expect(request.url).to eq('https://api.example.com/clients/123%2F..%2Fx%20y?source=chat&page=2&active=false')
    expect(request.body).to be_nil
    expect(request.missing).to eq([])
  end

  it 'drops values that do not fit their type and lists the required ones missing' do
    request = described_class.new(search, cpf: '  ', page: 'Infinity', active: 'maybe')

    expect(request.arguments).to eq('active' => true)
    expect(request.missing).to eq(['cpf'])
    expect(described_class.new(search, cpf: 'x' * 900).arguments['cpf'].length).to eq(described_class::MAX_VALUE)
  end

  it 'fills the JSON body template keeping the types of whole placeholders' do
    record = tool(http_method: 'POST', url: 'https://api.example.com/orders/{{order_id}}/cancel',
                  body_template: '{"reason":"Motivo: {{reason}}","amount":"{{amount}}","items":["{{reason}}"],"notify":true}',
                  parameters: [{ 'name' => 'order_id' }, { 'name' => 'reason' }, { 'name' => 'amount', 'type' => 'number' }])

    request = described_class.new(record, 'order_id' => 'A1', 'reason' => 'atraso', 'amount' => '10.5')

    expect(request.url).to eq('https://api.example.com/orders/A1/cancel')
    expect(JSON.parse(request.body)).to eq('reason' => 'Motivo: atraso', 'amount' => 10.5, 'items' => ['atraso'], 'notify' => true)
  end

  it 'sends the unused arguments as JSON without a template' do
    record = tool(http_method: 'PATCH', url: 'https://api.example.com/orders/{{order_id}}',
                  parameters: [{ 'name' => 'order_id' }, { 'name' => 'note' }])

    expect(JSON.parse(described_class.new(record, order_id: '7', note: 'Oi').body)).to eq('note' => 'Oi')
  end

  it 'sends the secret only in its header and marks a custom header as sensitive' do
    expect(described_class.new(search, {}).headers).to include('Authorization' => 'Bearer token-ficticio-abcd')
    expect(described_class.new(search, {}).sensitive).to eq([])

    keyed = tool(auth_type: 'header', auth_header_name: 'X-Api-Key', secret: 'chave-ficticia')
    request = described_class.new(keyed, {})
    expect(request.headers).to include('X-Api-Key' => 'chave-ficticia')
    expect(request.headers).not_to have_key('Authorization')
    expect(request.sensitive).to eq(['X-Api-Key'])
    expect(described_class.new(tool(auth_type: 'none'), {}).headers.keys).to eq(['Accept'])
  end
end
