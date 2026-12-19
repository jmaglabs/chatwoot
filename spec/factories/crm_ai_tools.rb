# frozen_string_literal: true

FactoryBot.define do
  # A lookup in another system. The host is fictitious: specs stub its DNS and the HTTP call.
  factory :crm_ai_tool do
    account
    sequence(:name) { |n| "Consultar pedido #{n}" }
    description { 'Consulta o status de um pedido pelo número.' }
    http_method { 'GET' }
    url { 'https://api.example.com/orders/{{order_id}}' }
    auth_type { 'bearer' }
    secret { 'token-ficticio-abcd' }
    parameters { [{ 'name' => 'order_id', 'type' => 'string', 'required' => true, 'description' => 'Número do pedido' }] }

    trait :action do
      sequence(:name) { |n| "Cancelar pedido #{n}" }
      description { 'Cancela um pedido.' }
      http_method { 'POST' }
      url { 'https://api.example.com/orders/{{order_id}}/cancel' }
      body_template { '{"reason":"{{reason}}","notify":true}' }
      parameters do
        [{ 'name' => 'order_id', 'type' => 'string', 'required' => true },
         { 'name' => 'reason', 'type' => 'string', 'required' => false }]
      end
    end

    trait :public do
      auth_type { 'none' }
      secret { nil }
    end

    # A remote MCP server with two allowed tools (spec/support/crm_ai_mcp_server.rb plays it).
    trait :mcp do
      kind { 'mcp' }
      sequence(:name) { |n| "Servidor de pedidos #{n}" }
      description { 'Sistema de pedidos da loja.' }
      url { 'https://mcp.example.com/mcp' }
      parameters { [] }
      mcp_tools do
        [{ 'name' => 'get_order', 'description' => 'Consulta um pedido pelo número.', 'read_only' => true,
           'input_schema' => { 'type' => 'object', 'properties' => { 'order_id' => { 'type' => 'string' } }, 'required' => ['order_id'] } },
         { 'name' => 'cancel_order', 'description' => 'Cancela um pedido.',
           'input_schema' => { 'type' => 'object',
                               'properties' => { 'order_id' => { 'type' => 'string' }, 'reason' => { 'type' => 'string' } },
                               'required' => ['order_id'] } }]
      end
    end
  end
end
