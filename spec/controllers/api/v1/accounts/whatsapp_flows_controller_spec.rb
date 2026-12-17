require 'rails_helper'

RSpec.describe 'Account WhatsApp Flows API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:url) { "/api/v1/accounts/#{account.id}/whatsapp_flows" }

  def cloud_inbox(target_account, name)
    channel = create(:channel_whatsapp, account: target_account, provider: 'whatsapp_cloud', sync_templates: false,
                                        validate_provider_config: false)
    channel.inbox.update!(name: name)
    channel.inbox
  end

  it 'lists the Flows of every inbox of the account with the inbox name' do
    inbox = cloud_inbox(account, 'Vendas')
    flow = create(:whatsapp_flow, inbox: inbox, flow_id: '501', name: 'Cadastro')
    create(:whatsapp_flow)

    get url, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['payload'].size).to eq(1)
    expect(response.parsed_body['payload'].first).to include(
      'id' => flow.id, 'inbox_id' => inbox.id, 'flow_id' => '501', 'name' => 'Cadastro',
      'status' => 'PUBLISHED', 'inbox_name' => 'Vendas', 'categories' => ['SIGN_UP'], 'lead_rules' => []
    )
  end

  it 'lists the Flows and the numbers of several inboxes' do
    sales = cloud_inbox(account, 'Vendas')
    support = cloud_inbox(account, 'Suporte')
    create(:whatsapp_flow, inbox: sales, name: 'Cadastro', synced_at: Time.zone.at(1_700_000_000))
    create(:whatsapp_flow, inbox: support, name: 'Agendamento', status: 'DRAFT')
    create(:whatsapp_flow, inbox: support, name: 'Pesquisa', status: 'DEPRECATED')

    get url, headers: admin.create_new_auth_token, as: :json

    body = response.parsed_body
    expect(body['payload'].map { |flow| [flow['name'], flow['inbox_name'], flow['status']] }).to eq(
      [%w[Agendamento Suporte DRAFT], %w[Cadastro Vendas PUBLISHED], %w[Pesquisa Suporte DEPRECATED]]
    )
    expect(body['inboxes'].pluck('id', 'name')).to eq([[support.id, 'Suporte'], [sales.id, 'Vendas']])
    expect(body['inboxes'].last).to include('phone_number' => sales.channel.phone_number,
                                            'business_account_id' => '123456789', 'synced_at' => 1_700_000_000)
  end

  it 'leaves out inboxes that are not WhatsApp Cloud API' do
    cloud = cloud_inbox(account, 'Oficial')
    other = create(:channel_whatsapp, account: account, provider: 'default', sync_templates: false,
                                      validate_provider_config: false).inbox
    create(:whatsapp_flow, inbox: other, account: account, name: 'Antigo')
    create(:inbox, account: account)

    get url, headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body['payload']).to be_empty
    expect(response.parsed_body['inboxes'].pluck('id')).to eq([cloud.id])
  end

  it 'never shows the Flows or the inboxes of another account' do
    other_account = create(:account)
    other_inbox = cloud_inbox(other_account, 'Outra conta')
    create(:whatsapp_flow, inbox: other_inbox, name: 'Segredo')
    mine = cloud_inbox(account, 'Minha')
    create(:whatsapp_flow, inbox: mine, name: 'Meu flow')

    get url, headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body['payload'].pluck('name')).to eq(['Meu flow'])
    expect(response.parsed_body['inboxes'].pluck('name')).to eq(['Minha'])

    get "/api/v1/accounts/#{other_account.id}/whatsapp_flows", headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unauthorized)
    expect(response.body).not_to include('Segredo')
  end

  it 'is for administrators only' do
    get url, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unauthorized)
  end
end
