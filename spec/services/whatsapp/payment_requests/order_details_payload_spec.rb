require 'rails_helper'

# Meta is simulated with WebMock: no real request and no real payment.
RSpec.describe Whatsapp::PaymentRequests::OrderDetailsPayload do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end
  let(:inbox) { channel.inbox }
  let(:contact) { create(:contact, account: account) }
  let(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: inbox, source_id: '5511999990000') }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: contact_inbox) }
  let(:pix_code) { build_pix_code(key: 'financeiro@example.com') }
  let(:params) do
    { amount_cents: 60_000, description: 'Mensalidade de julho', due_date: '2026-12-20', pix_code: pix_code,
      boleto_line: fake_boleto_line, payment_link: 'https://pagamento.example.com/abc' }
  end
  let(:meta_url) { 'https://graph.facebook.com/v22.0/123456789/messages' }

  before do
    travel_to(Time.utc(2026, 12, 17, 15, 0))
    create(:inbox_member, inbox: inbox, user: agent)
    create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact, message_type: :incoming)
  end

  def send_request(extra = {})
    PaymentRequests::SendService.new(conversation: conversation, user: agent, params: params.merge(extra)).perform
  end

  it 'keeps the text of the account within the limit of Meta' do
    account.update!(payment_request: { 'message' => 'Cobrança de {descricao}. ' * 20 })
    text = described_class.new(send_request(description: 'a' * 300)).payload.dig(:body, :text)

    expect(text).to start_with('Cobrança de *aaa')
    expect(text).to end_with("\n\nVencimento: 20/12/2026")
    expect(text.length).to be <= 1024
  end

  it 'builds the review_and_pay order with every payment method' do
    message = send_request
    payload = described_class.new(message).payload
    parameters = payload[:action][:parameters]

    expect(payload[:type]).to eq('order_details')
    expect(payload[:action][:name]).to eq('review_and_pay')
    expect(payload[:body][:text]).to include('*Mensalidade de julho*', 'Vencimento: 20/12/2026')
    expect(parameters).to include(type: 'digital-goods', payment_type: 'br', currency: 'BRL', total_amount: { value: 60_000, offset: 100 })
    expect(parameters[:reference_id]).to match(/\A[A-Za-z0-9_.-]{1,60}\z/)
    expect(parameters[:payment_settings]).to eq(
      [
        { type: 'pix_dynamic_code',
          pix_dynamic_code: { code: pix_code, merchant_name: 'LOJA EXEMPLO', key: 'financeiro@example.com', key_type: 'EMAIL' } },
        { type: 'boleto', boleto: { digitable_line: fake_boleto_line } },
        { type: 'payment_link', payment_link: { uri: 'https://pagamento.example.com/abc' } }
      ]
    )
  end

  it 'describes the order and its due date' do
    order = described_class.new(send_request).payload.dig(:action, :parameters, :order)

    expect(order).to include(status: 'pending', subtotal: { value: 60_000, offset: 100 }, tax: { value: 0, offset: 100 })
    expect(order[:items]).to eq([{ retailer_id: 'cobranca', name: 'Mensalidade de julho', amount: { value: 60_000, offset: 100 }, quantity: 1 }])
    # 20/12/2026 23:59:59 in Brasília (UTC-3).
    expect(order[:expiration]).to eq(timestamp: Time.utc(2026, 12, 21, 2, 59, 59).to_i.to_s, description: 'Vence em 20/12/2026')
  end

  it 'leaves out the expiration when there is no due date' do
    message = send_request(due_date: nil)

    expect(described_class.new(message).payload.dig(:action, :parameters, :order)).not_to have_key(:expiration)
  end

  it 'is sent to Meta as an interactive message by the reply job' do
    request = stub_request(:post, meta_url).with do |req|
      body = JSON.parse(req.body)
      body['type'] == 'interactive' && body['to'] == '5511999990000' &&
        body.dig('interactive', 'type') == 'order_details' &&
        body.dig('interactive', 'action', 'parameters', 'payment_settings').size == 3
    end.to_return(status: 200, body: { messages: [{ id: 'wamid.pagamento' }] }.to_json, headers: { 'Content-Type' => 'application/json' })

    message = send_request
    SendReplyJob.perform_now(message.id)

    expect(request).to have_been_requested.once
    expect(message.reload.source_id).to eq('wamid.pagamento')
  end

  it 'falls back to text when the message was not made for the interactive format' do
    message = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, content: 'oi',
                               content_attributes: { payment_request: { via: 'text', amount_cents: 100, payment_link: 'https://x.example.com' } })

    expect(described_class.new(message)).not_to be_applicable
  end
end
