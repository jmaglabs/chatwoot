require 'rails_helper'

RSpec.describe CrmAiTool do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }

  def errors_of(**attributes)
    tool = build(:crm_ai_tool, account: account, **attributes)
    tool.valid?
    tool.errors.messages.values.flatten
  end

  it 'keeps the secret encrypted, with only its last characters in clear and out of the audit' do
    tool = create(:crm_ai_tool, account: account, name: '  Consultar   pedido ', http_method: 'get', secret: '  token-ficticio-WXYZ ')

    expect(tool.reload).to have_attributes(name: 'Consultar pedido', http_method: 'GET', secret: 'token-ficticio-WXYZ', secret_hint: 'WXYZ')
    expect(tool.read_attribute_before_type_cast(:secret)).not_to include('token-ficticio')
    expect(Audited::Audit.where(auditable: tool).map { |audit| audit.audited_changes.to_json }.join).not_to include('token-ficticio')
    expect(tool.model_tool_name).to eq("api_#{tool.id}_consultar_pedido")
  end

  it 'drops the secret and the header without authentication, and the body template of a GET' do
    tool = create(:crm_ai_tool, account: account, auth_type: 'none', secret: 'token-ficticio', auth_header_name: 'X-Key',
                                body_template: '{"a":1}')

    expect(tool).to have_attributes(secret: nil, secret_hint: nil, auth_header_name: nil, body_template: nil)
  end

  it 'refuses URLs of local, private or unsafe places and servers chosen by the AI' do
    ['http://api.example.com/x', 'https://localhost/x', 'https://127.0.0.1/x', 'https://169.254.169.254/latest',
     'https://10.0.0.5/x', 'https://user:pass@api.example.com/x', 'ftp://api.example.com/x', ''].each do |url|
      expect(errors_of(url: url, parameters: [])).not_to be_empty, "expected #{url.inspect} to be refused"
    end
    expect(errors_of(url: 'https://{{host}}.example.com/x', parameters: [{ 'name' => 'host' }]))
      .to include(described_class.error_text(:url_placeholder_in_host))
  end

  it 'refuses unknown placeholders, invalid parameters and an invalid body template' do
    expect(errors_of(url: 'https://api.example.com/{{cpf}}')).to include(described_class.error_text(:placeholder_unknown, names: 'cpf'))
    expect(errors_of(parameters: [{ 'name' => 'Order Id' }])).to include(described_class.error_text(:parameter_name_invalid, name: 'Order Id'))
    expect(errors_of(parameters: [{ 'name' => 'order_id', 'type' => 'date' }]))
      .to include(described_class.error_text(:parameter_type_invalid, name: 'order_id'))
    expect(errors_of(parameters: [{ 'name' => 'order_id' }, { 'name' => 'order_id' }])).to include(described_class.error_text(:parameter_name_taken))
    too_many = Array.new(11) { |index| { 'name' => "p#{index}" } } + [{ 'name' => 'order_id' }]
    expect(errors_of(parameters: too_many)).to include(described_class.error_text(:parameters_too_many, max: 10))
    expect(errors_of(http_method: 'POST', body_template: '{nope')).to include(described_class.error_text(:body_invalid))
    expect(errors_of(http_method: 'POST', body_template: '{"x":"{{other}}"}'))
      .to include(described_class.error_text(:placeholder_unknown, names: 'other'))
  end

  it 'asks for a secret, a valid header name and encryption' do
    expect(errors_of(secret: '')).to include(described_class.error_text(:secret_blank))
    expect(errors_of(secret: "token\nX-Evil: 1")).to include(described_class.error_text(:secret_invalid))
    expect(errors_of(auth_type: 'header', auth_header_name: 'Host')).to include(described_class.error_text(:header_invalid))
    expect(errors_of(auth_type: 'header', auth_header_name: 'X-Api-Key')).to be_empty

    allow(CrmAiSetting).to receive(:encryption_available?).and_return(false)
    expect(errors_of).to include(described_class.error_text(:encryption_unavailable))
    expect(errors_of(auth_type: 'none')).to be_empty
  end

  it 'accepts an underscore in the key header, never a line break' do
    expect(errors_of(auth_type: 'header', auth_header_name: 'access_token')).to be_empty
    expect(errors_of(auth_type: 'header', auth_header_name: "X-Key\r\nHost")).to include(described_class.error_text(:header_invalid))
  end

  it 'keeps names unique in the account and limits how many there are' do
    create(:crm_ai_tool, account: account, name: 'Consultar pedido')

    expect(errors_of(name: 'CONSULTAR PEDIDO')).to include(described_class.error_text(:name_taken))
    expect(build(:crm_ai_tool, name: 'Consultar pedido')).to be_valid

    stub_const('CrmAiTool::MAX_PER_ACCOUNT', 1)
    expect(errors_of).to include(described_class.error_text(:too_many, max: 1))
  end

  it 'asks for the secret again when the saved one would go to another server' do
    tool = create(:crm_ai_tool, account: account)

    expect(tool.update(url: 'https://api.example.com/v2/orders/{{order_id}}')).to be(true)
    expect(tool.update(url: 'https://evil.example.net/orders/{{order_id}}')).to be(false)
    expect(tool.errors[:secret]).to include(described_class.error_text(:secret_again))
    expect(tool.update(url: 'https://evil.example.net/orders/{{order_id}}', secret: 'outro-token-ficticio')).to be(true)
  end

  describe 'a server MCP' do
    it 'keeps only its URL, authentication and chosen tools, with unique names for the AI' do
      tool = create(:crm_ai_tool, :mcp, account: account, http_method: 'GET', body_template: '{"a":1}',
                                        parameters: [{ 'name' => 'x', 'type' => 'string' }],
                                        mcp_tools: [{ name: 'get.order', description: "  Consulta\n#{'x' * 2000}", read_only: 'true',
                                                      input_schema: { properties: { id: { type: 'string' } } }, extra: 'drop' },
                                                    { name: 'get/order' }])

      expect(tool.reload).to have_attributes(kind: 'mcp', http_method: 'POST', body_template: nil, parameters: [])
      first = tool.mcp_tools.first
      expect(first.keys).to match_array(%w[name description input_schema read_only])
      expect(first).to include('read_only' => true, 'input_schema' => { 'type' => 'object', 'properties' => { 'id' => { 'type' => 'string' } } })
      expect(first['description'].length).to eq(described_class::MAX_MCP_DESCRIPTION)
      expect(tool.mcp_tools.second).to eq('name' => 'get/order', 'input_schema' => { 'type' => 'object' }, 'read_only' => false)
      expect(tool.mcp_model_tool_names).to eq('get.order' => "mcp_#{tool.id}_get_order", 'get/order' => "mcp_#{tool.id}_get_order_2")
      expect(tool.auth_headers).to eq('Authorization' => 'Bearer token-ficticio-abcd')
    end

    it 'asks for at least one valid tool' do
      expect(errors_of(kind: 'mcp', mcp_tools: [])).to include(described_class.error_text(:mcp_tools_blank))
      expect(errors_of(kind: 'mcp', mcp_tools: [{ name: 'a' }, { name: 'a' }])).to include(described_class.error_text(:mcp_tool_taken))
      expect(errors_of(kind: 'mcp', mcp_tools: [{ name: 'tem espaço' }]))
        .to include(described_class.error_text(:mcp_tool_invalid, name: 'tem espaço'))
      many = Array.new(described_class::MAX_MCP_TOOLS + 1) { |index| { name: "t#{index}" } }
      expect(errors_of(kind: 'mcp', mcp_tools: many)).to include(described_class.error_text(:mcp_tools_too_many, max: described_class::MAX_MCP_TOOLS))
      expect(errors_of(kind: 'outro')).to include(described_class.error_text(:kind_invalid))
    end

    it 'refuses schemas it cannot keep and placeholders in the URL' do
      expect(errors_of(kind: 'mcp', mcp_tools: [{ name: 'a', input_schema: { properties: [1] } }]))
        .to include(described_class.error_text(:mcp_tool_schema, name: 'a'))
      big = { properties: { a: { description: 'x' * described_class::MAX_MCP_SCHEMA } } }
      expect(errors_of(kind: 'mcp', mcp_tools: [{ name: 'a', input_schema: big }]))
        .to include(described_class.error_text(:mcp_tool_schema, name: 'a'))
      expect(errors_of(kind: 'mcp', mcp_tools: [{ name: 'a' }], url: 'https://mcp.example.com/{{x}}'))
        .to include(described_class.error_text(:url_placeholder_mcp))
    end

    it 'never changes kind after it is saved' do
      tool = create(:crm_ai_tool, :mcp, account: account)

      expect(tool.update(kind: 'http')).to be(false)
      expect(tool.errors[:kind]).to include(described_class.error_text(:kind_change))
    end
  end

  it 'leaves the agents that used it when it is removed' do
    tool = create(:crm_ai_tool, account: account)
    other = create(:crm_ai_tool, account: account)
    agent = create(:crm_ai_agent, account: account, tool_choices: [{ tool_id: tool.id, mode: 'read' }, { tool_id: other.id, mode: 'action' }])

    tool.destroy!

    expect(agent.reload.tool_choices).to eq([{ 'tool_id' => other.id, 'mode' => 'action' }])
  end
end
