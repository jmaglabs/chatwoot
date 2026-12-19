require 'rails_helper'

RSpec.describe 'CRM AI tools API', type: :request do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent_user) { create(:user, account: account, role: :agent) }
  let(:headers) { admin.create_new_auth_token }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_tools" }
  let(:json) { { 'Content-Type' => 'application/json' } }
  let(:params) do
    { name: 'Consultar pedido', description: 'Consulta o status de um pedido.', http_method: 'GET',
      url: 'https://api.example.com/orders/{{order_id}}', auth_type: 'bearer', secret: 'token-ficticio-WXYZ',
      parameters: [{ name: 'order_id', type: 'string', required: true, description: 'Número do pedido' }] }
  end

  before do
    allow(Resolv).to receive(:getaddresses).and_call_original
    allow(Resolv).to receive(:getaddresses).with('api.example.com').and_return(['93.184.216.34'])
  end

  it 'creates and lists tools, never showing the secret' do
    post path, params: params, headers: headers, as: :json

    expect(response).to have_http_status(:created)
    tool = CrmAiTool.last
    expect(response.parsed_body['payload']).to include('name' => 'Consultar pedido', 'secret_hint' => 'WXYZ', 'has_secret' => true,
                                                       'ai_name' => tool.model_tool_name, 'agents' => [])
    expect(response.body).not_to include('token-ficticio')
    expect(tool.secret).to eq('token-ficticio-WXYZ')

    agent = create(:crm_ai_agent, account: account, name: 'Luna', tool_choices: [{ tool_id: tool.id, mode: 'action' }])
    get path, headers: headers
    expect(response.parsed_body['payload'].first['agents']).to eq([{ 'id' => agent.id, 'name' => 'Luna', 'mode' => 'action' }])
    expect(response.parsed_body['meta']).to include('max_tools' => 30, 'max_parameters' => 10, 'encryption_available' => true)
    expect(response.body).not_to include('token-ficticio')
  end

  it 'changes a tool keeping its secret, shows it and removes it from the agents' do
    tool = create(:crm_ai_tool, account: account, secret: 'token-ficticio-WXYZ')
    agent = create(:crm_ai_agent, account: account, tool_choices: [{ tool_id: tool.id, mode: 'action' }])

    patch "#{path}/#{tool.id}", params: { name: 'Pedido', secret: '', account_id: 0 }, headers: headers, as: :json
    expect(response).to have_http_status(:ok)
    expect(tool.reload).to have_attributes(name: 'Pedido', secret: 'token-ficticio-WXYZ', account_id: account.id)

    get "#{path}/#{tool.id}", headers: headers
    expect(response.parsed_body['payload']['name']).to eq('Pedido')

    delete "#{path}/#{tool.id}", headers: headers
    expect(response).to have_http_status(:no_content)
    expect(CrmAiTool.exists?(tool.id)).to be(false)
    expect(agent.reload.tool_choices).to eq([])
  end

  it 'refuses unsafe addresses and a saved secret sent to another server' do
    post path, params: params.merge(url: 'https://169.254.169.254/latest'), headers: headers, as: :json
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body).to include('message' => CrmAiTool.error_text(:url_internal_address), 'attributes' => ['url'])

    tool = create(:crm_ai_tool, account: account)
    patch "#{path}/#{tool.id}", params: { url: 'https://other.example.com/x' }, headers: headers, as: :json
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['message']).to eq(CrmAiTool.error_text(:secret_again))
  end

  it 'is only for administrators of the account' do
    tool = create(:crm_ai_tool, account: account)

    get path, headers: agent_user.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)
    post "#{path}/test", params: params, headers: agent_user.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)

    other_admin = create(:user, account: create(:account), role: :administrator)
    get "/api/v1/accounts/#{account.id}/crm/ai_tools/#{tool.id}", headers: other_admin.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)
  end

  it 'tests the form with a real call, without saving, and with the saved secret of a tool' do
    stub_request(:get, 'https://api.example.com/orders/A1').with(headers: { 'Authorization' => 'Bearer token-ficticio-WXYZ' })
                                                           .to_return(status: 200, body: '{"status":"enviado"}', headers: json)

    post "#{path}/test", params: params.merge(arguments: { order_id: 'A1' }), headers: headers, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['payload']).to include('ok' => true, 'status' => 'ok', 'http_status' => 200,
                                                       'preview' => '{"status":"enviado"}', 'content_type' => 'application/json')
    expect(CrmAiTool.count).to eq(0)

    tool = create(:crm_ai_tool, account: account, secret: 'token-ficticio-WXYZ', name: 'Salva')
    post "#{path}/test", params: { id: tool.id, url: 'https://api.example.com/orders/{{order_id}}', arguments: { order_id: 'A1' } },
                         headers: headers, as: :json
    expect(response.parsed_body['payload']['status']).to eq('ok')
    expect(tool.reload.name).to eq('Salva')
  end

  it 'tells what is missing or wrong in the form and limits tests per minute' do
    post "#{path}/test", params: params, headers: headers, as: :json
    expect(response.parsed_body['payload']).to include('ok' => false, 'status' => 'missing_arguments', 'missing' => ['order_id'])

    post "#{path}/test", params: params.merge(url: 'http://localhost/x'), headers: headers, as: :json
    expect(response).to have_http_status(:unprocessable_content)

    stub_const('Crm::AiTools::Tester::MAX_PER_MINUTE', 1)
    post "#{path}/test", params: params, headers: headers, as: :json
    expect(response).to have_http_status(:too_many_requests)
    expect(response.parsed_body['message']).to eq(CrmAiTool.error_text(:test_limit))
  end
end
