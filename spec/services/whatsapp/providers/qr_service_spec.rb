require 'rails_helper'

RSpec.describe Whatsapp::Providers::QrService do
  include_context 'with whatsapp qr providers'

  let!(:channel) { create_qr_channel(provider: 'uazapi') }
  let(:service) { described_class.new(whatsapp_channel: channel) }
  let(:conversation) { create(:conversation, inbox: channel.inbox, account: channel.account) }
  let(:chat) { '5511977776666' }

  def build_message(attributes = {})
    create(:message, { conversation: conversation, account: channel.account, inbox: channel.inbox, message_type: :outgoing,
                       content: 'Olá' }.merge(attributes))
  end

  def stub_text(id = 'SENT1')
    stub_request(:post, qr_url('uazapi', '/send/text')).to_return(qr_json({ messageid: id }))
  end

  def stub_read
    stub_request(:post, qr_url('uazapi', '/message/markread')).to_return(qr_json({}))
  end

  it 'sends text with the reply and marks the last contact message as read' do
    original = build_message(message_type: :incoming, source_id: 'IN1')
    message = build_message(content_attributes: { in_reply_to: original.id })
    send = stub_request(:post, qr_url('uazapi', '/send/text')).with(body: { number: chat, text: 'Olá', replyid: 'IN1' }.to_json)
                                                              .to_return(qr_json({ messageid: 'SENT1' }))
    read = stub_request(:post, qr_url('uazapi', '/message/markread')).with(body: { id: ['IN1'] }.to_json).to_return(qr_json({}))

    expect(service.send_message(chat, message)).to eq('SENT1')
    expect([send, read]).to all(have_been_requested)
  end

  it 'sends interactive options as a numbered list' do
    message = build_message(content: 'Escolha', content_type: 'input_select',
                            content_attributes: { items: [{ title: 'Sim', value: 's' }, { title: 'Não', value: 'n' }] })
    send = stub_request(:post, qr_url('uazapi', '/send/text')).with { |request| JSON.parse(request.body)['text'] == "Escolha\n1. Sim\n2. Não" }
                                                              .to_return(qr_json({ messageid: 'SENT1' }))

    service.send_message(chat, message)

    expect(send).to have_been_requested
  end

  it 'sends an attachment as base64 with the caption' do
    message = build_message(content: 'Foto')
    message.attachments.create!(account_id: channel.account_id, file_type: :image,
                                file: { io: StringIO.new('png-bytes'), filename: 'foto.png', content_type: 'image/png' })
    send = stub_request(:post, qr_url('uazapi', '/send/media')).with do |request|
      body = JSON.parse(request.body)
      body.values_at('type', 'file', 'mimetype', 'text') == ['image', Base64.strict_encode64('png-bytes'), 'image/png', 'Foto']
    end.to_return(qr_json({ messageid: 'IMG1' }))

    expect(service.send_message(chat, message.reload)).to eq('IMG1')
    expect(send).to have_been_requested
  end

  it 'sends a location and a contact as such, and marks the message failed when the provider refuses' do
    build_message(message_type: :incoming, source_id: 'IN1')
    stub_read
    location = stub_request(:post, qr_url('uazapi', '/send/location')).to_return(qr_json({ messageid: 'LOC1' }))
    stub_request(:post, qr_url('uazapi', '/send/contact')).to_return(qr_json({ error: 'not connected' }, status: 500))
    place, card = Array.new(2) { build_message(content: nil) }
    place.attachments.create!(account_id: channel.account_id, file_type: :location, coordinates_lat: -23.5, coordinates_long: -46.6)
    card.attachments.create!(account_id: channel.account_id, file_type: :contact, fallback_title: '+5511988887777', meta: { firstName: 'Maria' })

    expect(service.send_message(chat, place.reload)).to eq('LOC1')
    expect(location).to have_been_requested
    expect(service.send_message(chat, card.reload)).to be_nil
    expect(card.reload).to have_attributes(status: 'failed', external_error: include('not connected'))
  end

  it 'sends audio as a voice note without a caption' do
    message = build_message(content: 'ignored')
    message.attachments.create!(account_id: channel.account_id, file_type: :audio,
                                file: { io: StringIO.new('ogg-bytes'), filename: 'voz.ogg', content_type: 'audio/ogg' })
    send = stub_request(:post, qr_url('uazapi', '/send/media')).with { |request| JSON.parse(request.body)['type'] == 'ptt' }
                                                               .to_return(qr_json({ messageid: 'AUD1' }))

    service.send_message(chat, message.reload)

    expect(WebMock).to(have_requested(:post, qr_url('uazapi', '/send/media')).with { |request| !JSON.parse(request.body).key?('text') })
    expect(send).to have_been_requested
  end

  it 'marks the message failed with the provider error' do
    message = build_message
    stub_request(:post, qr_url('uazapi', '/send/text')).to_return(qr_json({ error: 'not connected' }, status: 500))

    expect(service.send_message(chat, message)).to be_nil
    expect(message.reload).to have_attributes(status: 'failed', external_error: 'Uazapi returned HTTP 500: not connected')
  end

  it 'still returns the id when the read receipt fails' do
    build_message(message_type: :incoming, source_id: 'IN1')
    stub_text
    stub_request(:post, qr_url('uazapi', '/message/markread')).to_return(status: 500)
    stub_request(:post, qr_url('uazapi', '/chat/read')).to_return(status: 500)

    expect(service.send_message(chat, build_message)).to eq('SENT1')
  end

  it 'marks templates as unsupported' do
    message = build_message

    expect(service.send_template(chat, {}, message)).to be_nil
    expect(message.reload).to have_attributes(status: 'failed', external_error: I18n.t('errors.whatsapp.qr.templates_unsupported'))
  end

  it 'is valid only while the provider is configured' do
    expect(service.validate_provider_config?).to be(true)

    configure_qr_provider('uazapi', enabled: false)
    expect(service.validate_provider_config?).to be(false)
  end

  it 'is used by SendReplyJob through the channel' do
    stub_text
    stub_read
    message = build_message

    expect(channel.send_message(chat, message)).to eq('SENT1')
  end
end
