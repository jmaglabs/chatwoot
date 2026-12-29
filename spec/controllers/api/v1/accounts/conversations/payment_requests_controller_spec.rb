require 'rails_helper'

RSpec.describe 'Conversation payment request API', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:outsider) { create(:user, account: account, role: :agent) }
  let(:channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end
  let(:inbox) { channel.inbox }
  let(:contact) { create(:contact, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact, assignee: agent) }
  let(:url) { "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/payment_request" }
  let(:params) do
    { amount_cents: 60_000, description: 'Mensalidade de julho', due_date: 3.days.from_now.to_date.iso8601,
      pix_code: build_pix_code(key: '12345678909'), boleto_line: fake_boleto_line, payment_link: 'https://pagamento.example.com/abc' }
  end

  def error_for(key, **)
    I18n.t("payment_requests.errors.#{key}", **)
  end

  before do
    create(:inbox_member, inbox: inbox, user: agent)
    create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact, message_type: :incoming)
  end

  it 'tells how the request will be delivered' do
    get url, headers: agent.create_new_auth_token, as: :json

    expect(response.parsed_body).to eq('can_reply' => true, 'delivery' => 'whatsapp_cloud', 'blocked_reason' => nil,
                                       'methods' => %w[pix boleto link], 'button_label' => nil)
  end

  it 'creates the message with the payment request and who sent it' do
    post url, params: params, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    message = conversation.messages.last
    request = message.content_attributes['payment_request']
    expect(message.sender).to eq(agent)
    expect(message.message_type).to eq('outgoing')
    expect(request).to include(
      'amount_cents' => 60_000, 'currency' => 'BRL', 'description' => 'Mensalidade de julho',
      'pix_key' => '12345678909', 'pix_key_type' => 'CPF', 'pix_merchant_name' => 'LOJA EXEMPLO',
      'boleto_line' => fake_boleto_line, 'payment_link' => 'https://pagamento.example.com/abc', 'via' => 'interactive'
    )
    expect(request['reference_id']).to match(/\Acw-#{account.id}-#{conversation.display_id}-[A-Za-z0-9]{10}\z/o)
    expect(request['requested_by']).to include('id' => agent.id, 'type' => 'User', 'name' => agent.available_name)
    expect(message.content).to include('R$ 600,00', 'Mensalidade de julho', 'https://pagamento.example.com/abc')
  end

  it 'sends nothing to who is in the blacklist, and tells why', :aggregate_failures do
    ContactBlacklist.add!(contact)

    get url, headers: agent.create_new_auth_token, as: :json
    expect(response.parsed_body['blocked_reason']).to eq('contact_blacklisted')

    expect { post url, params: params, headers: agent.create_new_auth_token, as: :json }.not_to change(conversation.messages, :count)
    expect(response.parsed_body['error']).to eq(error_for('contact_blacklisted'))
  end

  it 'accepts a boleto line typed with dots and spaces' do
    formatted = '23793.38128 60000.000003 00000.000400 1 84340000060000'
    post url, params: { amount_cents: 100, description: 'Taxa', boleto_line: formatted }, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(conversation.messages.last.content_attributes.dig('payment_request', 'boleto_line')).to eq(fake_boleto_line)
  end

  it 'asks for the PIX key when the code does not carry it (WhatsApp Cloud)' do
    dynamic = build_pix_code(url: 'pix.example.com/qr/v2/abc123')
    post url, params: params.merge(pix_code: dynamic), headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['error']).to eq(error_for('pix_key_required'))

    post url, params: params.merge(pix_code: dynamic, pix_key: '12.345.678/0001-99'), headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(conversation.messages.last.content_attributes['payment_request']).to include('pix_key' => '12345678000199', 'pix_key_type' => 'CNPJ')
  end

  {
    'amount_invalid' => { amount_cents: 0 },
    'description_required' => { description: '  ' },
    'method_required' => { pix_code: '', boleto_line: '', payment_link: '' },
    'pix_invalid' => { pix_code: '00020126580014br.gov.bcb.pix0136' },
    'boleto_invalid' => { boleto_line: '1234' },
    'link_invalid' => { payment_link: 'http://pagamento.example.com' },
    'due_date_past' => { due_date: '2020-01-01' },
    'due_date_invalid' => { due_date: '31/12/2026' }
  }.each do |key, change|
    it "refuses with #{key}" do
      post url, params: params.merge(change), headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to eq(error_for(key, max: PaymentRequests::SendService::MAX_DESCRIPTION, methods: 'PIX, boleto or link'))
      expect(conversation.messages.where("content_attributes::text LIKE '%payment_request%'")).to be_empty
    end
  end

  it 'refuses outside the 24-hour window of the WhatsApp Cloud API' do
    conversation.messages.update_all(created_at: 2.days.ago) # rubocop:disable Rails/SkipsModelValidations

    get url, headers: agent.create_new_auth_token, as: :json
    expect(response.parsed_body['can_reply']).to be(false)

    post url, params: params, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['error']).to eq(error_for('outside_window'))
  end

  it 'respects the emergency pause and the sending hours of the inbox' do
    CrmSendSetting.create!(account: account, paused: true, paused_at: Time.current)
    post url, params: params, headers: agent.create_new_auth_token, as: :json
    expect(response.parsed_body['error']).to eq(error_for('account_paused'))

    CrmSendSetting.find_by(account: account).update!(paused: false)
    create(:crm_send_guard, inbox: inbox, window_start: '09:00', window_end: '18:00', timezone: 'UTC')
    travel_to(Time.utc(2026, 12, 16, 22, 0)) do
      get url, headers: agent.create_new_auth_token, as: :json
      expect(response.parsed_body['blocked_reason']).to eq('outside_hours')
    end
  end

  it 'sends formatted text on other channels' do
    api_inbox = create(:inbox, account: account)
    create(:inbox_member, inbox: api_inbox, user: agent)
    other = create(:conversation, account: account, inbox: api_inbox, contact: contact, assignee: agent)
    other_url = "/api/v1/accounts/#{account.id}/conversations/#{other.display_id}/payment_request"
    dynamic = build_pix_code(url: 'pix.example.com/qr/v2/abc123')

    get other_url, headers: agent.create_new_auth_token, as: :json
    expect(response.parsed_body['delivery']).to eq('text')

    post other_url, params: params.merge(pix_code: dynamic), headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    message = other.messages.last
    expect(message.content_attributes['payment_request']).to include('via' => 'text', 'pix_code' => dynamic)
    expect(message.content).to include(dynamic, fake_boleto_line, 'R$ 600,00')
  end

  it 'offers and accepts only the methods the account keeps on', :aggregate_failures do
    account.update!(payment_request: { 'boleto_enabled' => false, 'button_label' => ' Cobrar cliente ' })

    get url, headers: agent.create_new_auth_token, as: :json
    expect(response.parsed_body).to include('methods' => %w[pix link], 'button_label' => 'Cobrar cliente')

    post url, params: params, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['error']).to eq(error_for('method_off', methods: 'boleto'))

    post url, params: params.except(:boleto_line), headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)

    account.update!(payment_request: { 'pix_enabled' => false, 'boleto_enabled' => false, 'link_enabled' => false })
    post url, params: params, headers: agent.create_new_auth_token, as: :json
    expect(response.parsed_body['error']).to eq(error_for('methods_off'))
  end

  it 'keeps in the message the texts of the account when it was sent', :aggregate_failures do
    template = "Olá!\nCobrança de {descricao}, *obrigado*."
    account.update!(payment_request: { 'message' => template, 'pix_label' => 'Pagar com PIX', 'link_label' => ' ' })
    post url, params: params, headers: agent.create_new_auth_token, as: :json

    message = conversation.messages.last
    request = message.content_attributes['payment_request']
    expect(request).to include('message_template' => template, 'labels' => { 'pix' => 'Pagar com PIX' })
    expect(message.content).to include("Olá!\n\nCobrança de **Mensalidade de julho**, \\*obrigado\\*.")
    expect(message.content).to include('**Pagar com PIX:**', '**Link de pagamento:**')
    body = Whatsapp::PaymentRequests::OrderDetailsPayload.new(message).payload.dig(:body, :text)
    expect(body).to start_with("Olá!\nCobrança de *Mensalidade de julho*, *obrigado*.\n\nVencimento:")
  end

  it 'copies nothing to the message with the default texts' do
    post url, params: params, headers: agent.create_new_auth_token, as: :json

    expect(conversation.messages.last.content_attributes['payment_request'].keys).not_to include('message_template', 'labels')
  end

  it 'follows the conversation permission' do
    post url, params: params, headers: outsider.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unauthorized)
  end
end
