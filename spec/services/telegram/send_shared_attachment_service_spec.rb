require 'rails_helper'

RSpec.describe Telegram::SendSharedAttachmentService do
  let(:channel) { create(:channel_telegram) }
  let(:conversation) { create(:conversation, inbox: channel.inbox, additional_attributes: { 'chat_id' => '123' }) }
  let(:message) { create(:message, message_type: :outgoing, content: nil, conversation: conversation) }
  let(:ok) { { status: 200, body: { ok: true, result: { message_id: 77 } }.to_json, headers: { 'Content-Type' => 'application/json' } } }

  def send_attachment(attributes)
    message.attachments.create!(account_id: message.account_id, **attributes)
    channel.send_message_on_telegram(message.reload)
  end

  def telegram(method)
    stub_request(:post, "#{channel.telegram_api_url}/#{method}")
  end

  it 'sends coordinates as a location' do
    request = telegram('sendLocation').with(body: { chat_id: '123', latitude: '-23.5505000', longitude: '-46.6333000' }).to_return(ok)

    expect(send_attachment(file_type: :location, coordinates_lat: -23.5505, coordinates_long: -46.6333)).to eq(77)
    expect(request).to have_been_requested
  end

  it 'sends a named location as a venue, in the business chat it came from' do
    conversation.update!(additional_attributes: { 'chat_id' => '123', 'business_connection_id' => 'biz' })
    request = telegram('sendVenue').with(
      body: { chat_id: '123', business_connection_id: 'biz', latitude: '-23.5505000', longitude: '-46.6333000', title: 'Loja',
              address: 'Praça da Sé' }
    ).to_return(ok)

    send_attachment(file_type: :location, coordinates_lat: -23.5505, coordinates_long: -46.6333, meta: { name: 'Loja', address: 'Praça da Sé' })
    expect(request).to have_been_requested
  end

  it 'sends name and phone of a contact' do
    request = telegram('sendContact').with(body: { chat_id: '123', phone_number: '+5511988887777', first_name: 'Maria', last_name: 'Souza' })
                                     .to_return(ok)

    send_attachment(file_type: :contact, fallback_title: '+5511988887777', meta: { firstName: 'Maria', lastName: 'Souza' })
    expect(request).to have_been_requested
  end

  it 'adds a vCard when the agent marked the email or the company' do
    request = telegram('sendContact').with { |req| URI.decode_www_form(req.body).to_h['vcard'].include?('EMAIL:maria@example.com') }.to_return(ok)

    send_attachment(file_type: :contact, fallback_title: '+5511988887777', meta: { firstName: 'Maria', email: 'maria@example.com' })
    expect(request).to have_been_requested
  end

  it 'marks the message failed with the error of Telegram' do
    telegram('sendLocation').to_return(status: 403, body: { ok: false, error_code: 403, description: 'Forbidden: bot was blocked' }.to_json,
                                       headers: { 'Content-Type' => 'application/json' })

    expect(send_attachment(file_type: :location, coordinates_lat: 1.0, coordinates_long: 2.0)).to be_nil
    expect(message.reload).to have_attributes(status: 'failed', external_error: '403, Forbidden: bot was blocked')
  end
end
