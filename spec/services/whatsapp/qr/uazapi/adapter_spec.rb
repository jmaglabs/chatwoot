require 'rails_helper'

RSpec.describe Whatsapp::Qr::Uazapi::Adapter do
  include_context 'with whatsapp qr providers'

  let!(:channel) { create_qr_channel(provider: 'uazapi') }
  let(:adapter) { Whatsapp::Qr::Providers.adapter_for(channel) }
  let(:token_header) { { 'Token' => WhatsappQrSpecHelpers::UAZAPI_TEST_INSTANCE_TOKEN } }

  def uazapi(path)
    qr_url('uazapi', path)
  end

  describe 'instance setup' do
    it 'creates the instance with the admin token and its webhook with the instance token' do
      channel

      expect(WebMock).to have_requested(:post, uazapi('/instance/create')).with(headers: { 'Admintoken' => 'fake-uazapi-admin-token' })
      expect(WebMock).to(have_requested(:post, uazapi('/webhook')).with(headers: token_header) do |request|
        body = JSON.parse(request.body)
        body['url'].include?("/webhooks/whatsapp_qr/uazapi/#{channel.provider_config['webhook_token']}") &&
          body['excludeMessages'] == ['wasSentByApi']
      end)
    end

    it 'does not create a second instance when one is already stored' do
      channel
      WebMock.reset_executed_requests!
      stub_qr_setup('uazapi')

      adapter.setup!(webhook_url: 'https://chat.example.test/x')

      expect(WebMock).not_to have_requested(:post, uazapi('/instance/create'))
    end

    it 'keeps going when a connection is already in progress' do
      channel
      stub_request(:post, uazapi('/instance/connect')).to_return(qr_json({}, status: 409))

      expect { adapter.reconnect! }.not_to raise_error
    end
  end

  describe '#connection and #qr_code' do
    it 'maps the status and reads the owner' do
      stub_request(:get, uazapi('/instance/status')).with(headers: token_header)
                                                    .to_return(qr_json({ instance: { status: 'connected', profileName: 'Loja Teste' },
                                                                         status: { connected: true, jid: '5511988887777:12@s.whatsapp.net' } }))

      expect(adapter.connection(need_me: true)).to eq('status' => 'WORKING', 'me_phone' => '5511988887777', 'me_name' => 'Loja Teste')
    end

    it 'reports an instance removed on the server as missing' do
      stub_request(:get, uazapi('/instance/status')).to_return(qr_json({ error: 'Invalid token' }, status: 401))

      expect(adapter.connection).to eq('status' => 'MISSING')
    end

    it 'returns the QR code' do
      stub_request(:get, uazapi('/instance/status')).to_return(qr_json({ instance: { status: 'connecting', qrcode: 'data:image/png;base64,UVI=' } }))

      expect(adapter.qr_code).to eq('data:image/png;base64,UVI=')
    end
  end

  describe 'sending' do
    it 'sends text with the reply and media with its type' do
      text = stub_request(:post, uazapi('/send/text')).with(headers: token_header,
                                                            body: { number: '5511977776666', text: 'Oi', replyid: 'ABC' }.to_json)
                                                      .to_return(qr_json({ messageid: 'SENT1' }))
      audio = stub_request(:post, uazapi('/send/media'))
              .with(body: { number: '5511977776666', type: 'ptt', file: 'QUFB', mimetype: 'audio/ogg' }.to_json)
              .to_return(qr_json({ id: '5511988887777:SENT2' }))

      expect(adapter.send_text('5511977776666', 'Oi', reply_to: 'ABC')).to eq('SENT1')
      expect(adapter.send_media('5511977776666', { kind: 'audio', data: 'QUFB', mimetype: 'audio/ogg', filename: 'a.ogg' })).to eq('SENT2')
      expect([text, audio]).to all(have_been_requested)
    end

    it 'marks the contact message as read' do
      read = stub_request(:post, uazapi('/message/markread')).with(body: { id: ['IN1'] }.to_json).to_return(qr_json({}))

      adapter.mark_read('5511977776666', 'IN1')

      expect(read).to have_been_requested
    end

    describe 'location and contact' do
      let(:message) { create(:message, account: channel.account, inbox: channel.inbox, message_type: :outgoing, content: nil) }

      def shared(attributes)
        message.attachments.create!(account_id: channel.account_id, **attributes)
        SharedAttachments::Outgoing.for(message.reload)
      end

      it 'sends the location with its name and address' do
        send = stub_request(:post, uazapi('/send/location'))
               .with(body: { number: '5511977776666', name: 'Loja', address: 'Praça da Sé', latitude: -23.5505, longitude: -46.6333 }.to_json)
               .to_return(qr_json({ messageid: 'LOC1' }))

        place = shared(file_type: :location, coordinates_lat: -23.5505, coordinates_long: -46.6333,
                       meta: { 'name' => 'Loja', 'address' => 'Praça da Sé' })
        expect(adapter.send_location('5511977776666', place)).to eq('LOC1')
        expect(send).to have_been_requested
      end

      it 'sends coordinates only' do
        send = stub_request(:post, uazapi('/send/location'))
               .with(body: { number: '5511977776666', latitude: -23.5505, longitude: -46.6333 }.to_json)
               .to_return(qr_json({ messageid: 'LOC1' }))

        adapter.send_location('5511977776666', shared(file_type: :location, coordinates_lat: -23.5505, coordinates_long: -46.6333))
        expect(send).to have_been_requested
      end

      it 'sends the contact with only what the agent marked' do
        send = stub_request(:post, uazapi('/send/contact'))
               .with(body: { number: '5511977776666', fullName: 'Maria', phoneNumber: '5511988887777' }.to_json)
               .to_return(qr_json({ messageid: 'LOC1' }))

        adapter.send_contact('5511977776666', shared(file_type: :contact, fallback_title: '+5511988887777', meta: { 'firstName' => 'Maria' }))
        expect(send).to have_been_requested
      end

      it 'sends the email and the company' do
        send = stub_request(:post, uazapi('/send/contact'))
               .with(body: { number: '5511977776666', fullName: 'Maria Souza Lima', phoneNumber: '5511988887777', organization: 'Padaria Exemplo',
                             email: 'maria@example.com' }.to_json)
               .to_return(qr_json({ messageid: 'LOC1' }))

        card = { 'firstName' => 'Maria', 'lastName' => 'Souza Lima', 'waId' => '551188887777', 'email' => 'maria@example.com',
                 'company' => 'Padaria Exemplo' }
        adapter.send_contact('5511977776666', shared(file_type: :contact, fallback_title: '+5511988887777', meta: card))
        expect(send).to have_been_requested
      end
    end
  end

  describe 'webhooks' do
    it 'accepts only the instance token of the inbox' do
      expect(adapter.authentic_webhook?({}, { 'token' => WhatsappQrSpecHelpers::UAZAPI_TEST_INSTANCE_TOKEN })).to be(true)
      expect(adapter.authentic_webhook?({}, { 'token' => 'other-token' })).to be(false)
      expect(adapter.authentic_webhook?({}, {})).to be(false)
    end

    it 'never queues the token' do
      payload = { 'EventType' => 'messages', 'message' => {}, 'token' => 'secret', 'owner' => '5511988887777' }

      expect(adapter.queued_payload(payload).keys).to eq(%w[EventType message])
    end

    it 'turns a message into a message event, with the phone behind a lid' do
      payload = { 'EventType' => 'messages', 'message' => {
        'messageid' => 'MSG1', 'chatid' => '123456789012345@lid', 'sender_pn' => '5511977776666@s.whatsapp.net',
        'fromMe' => false, 'senderName' => 'Cliente Teste', 'messageType' => 'Conversation', 'text' => 'Olá'
      } }

      expect(adapter.events(payload)).to eq([{ 'type' => 'message', 'id' => 'MSG1', 'chat' => '5511977776666', 'from_me' => false,
                                               'push_name' => 'Cliente Teste', 'text' => 'Olá' }])
    end

    it 'skips groups and messages sent by the API' do
      group = { 'EventType' => 'messages', 'message' => { 'messageid' => 'G1', 'chatid' => '1203@g.us', 'isGroup' => true, 'text' => 'x' } }
      api = { 'EventType' => 'messages', 'message' => { 'messageid' => 'A1', 'chatid' => '5511977776666@s.whatsapp.net',
                                                        'wasSentByApi' => true, 'text' => 'x' } }

      expect(adapter.events(group) + adapter.events(api)).to be_empty
    end

    it 'keeps a reference to download the media' do
      payload = { 'EventType' => 'messages', 'message' => {
        'messageid' => 'IMG1', 'chatid' => '5511977776666@s.whatsapp.net', 'messageType' => 'ImageMessage', 'mediaType' => 'image',
        'content' => { 'mimetype' => 'image/jpeg', 'caption' => 'Foto' }
      } }

      expect(adapter.events(payload).first).to include('text' => 'Foto', 'media' => { 'kind' => 'image', 'mimetype' => 'image/jpeg',
                                                                                      'filename' => nil, 'ref' => { 'id' => 'IMG1' } })
    end

    it 'turns receipts and connection changes into events' do
      receipt = { 'EventType' => 'messages_update', 'event' => { 'Type' => 'Read', 'MessageIDs' => %w[SENT1 SENT2] } }
      own = { 'EventType' => 'messages_update', 'event' => { 'Type' => 'Read', 'IsFromMe' => true, 'MessageIDs' => ['X'] } }
      connection = { 'EventType' => 'connection', 'instance' => { 'status' => 'disconnected' } }

      expect(adapter.events(receipt)).to eq([{ 'type' => 'status', 'ids' => %w[SENT1 SENT2], 'status' => 'read' }])
      expect(adapter.events(own)).to be_empty
      expect(adapter.events(connection)).to eq([{ 'type' => 'connection', 'status' => 'STOPPED', 'me_phone' => nil, 'me_name' => nil }])
    end
  end

  it 'downloads media from the https link given by the API' do
    stub_request(:post, uazapi('/message/download')).with(body: hash_including('id' => 'IMG1'))
                                                    .to_return(qr_json({ fileURL: 'https://files.uazapi.test/foto.jpg', mimetype: 'image/jpeg' }))
    stub_request(:get, 'https://files.uazapi.test/foto.jpg').to_return(status: 200, body: 'fake image', headers: { 'Content-Type' => 'image/jpeg' })

    file = adapter.download({ 'id' => 'IMG1' }, max_size: 1.megabyte)

    expect(file[:io].read).to eq('fake image')
    expect(file[:content_type]).to eq('image/jpeg')
  end

  it 'refuses media links that are not https' do
    stub_request(:post, uazapi('/message/download')).to_return(qr_json({ fileURL: 'http://files.uazapi.test/foto.jpg' }))

    expect { adapter.download({ 'id' => 'IMG1' }, max_size: 1.megabyte) }.to raise_error(Whatsapp::Qr::Client::Error, 'Media URL is not https')
  end

  it 'checks the Super Admin URL and admin token by listing the instances' do
    stub_request(:get, uazapi('/instance/all')).with(headers: { 'Admintoken' => 'fake-uazapi-admin-token' }).to_return(qr_json([{}]))
    configure_qr_provider('uazapi')

    expect(described_class.test_connection(Whatsapp::Qr::Settings.for('uazapi')))
      .to eq(I18n.t('super_admin.whatsapp_qr.test.instances', count: 1))
  end

  describe 'reactions' do
    it 'reacts to a message of the customer, of up to 7 days, and removes the reaction' do
      react = stub_request(:post, uazapi('/message/react')).with(headers: token_header, body: { id: 'MSG1', text: '👍' }.to_json)
                                                           .to_return(qr_json({ id: '5511988887777:R1', messageid: 'R1' }))
      remove = stub_request(:post, uazapi('/message/react')).with(body: { id: 'MSG1', text: '' }.to_json)
                                                            .to_return(qr_json({ id: '5511988887777:R2' }))

      expect(adapter.send_reaction('5511977776666', 'MSG1', '👍')).to eq('R1')
      expect(adapter.send_reaction('5511977776666', 'MSG1', nil)).to eq('R2')
      expect([react, remove]).to all(have_been_requested.once)
      expect(adapter.reaction_max_age).to eq(7.days)
    end

    it 'reads the ones it receives, but not the echo of the ones sent from here' do
      message = { 'messageType' => 'ReactionMessage', 'messageid' => 'R1', 'chatid' => '5511977776666@s.whatsapp.net', 'fromMe' => false,
                  'reaction' => '5511988887777:SENT1', 'text' => '🙏', 'messageTimestamp' => 1_766_300_000_123 }
      events = ->(extra) { adapter.events('EventType' => 'messages', 'message' => message.merge(extra)) }
      event = { 'type' => 'reaction', 'id' => 'R1', 'message_id' => 'SENT1', 'from_me' => false, 'emoji' => '🙏', 'reacted_at' => 1_766_300_000 }

      expect(events.call({})).to eq([event])
      expect(events.call('text' => '')).to eq([event.merge('emoji' => nil)])
      expect(events.call('reaction' => '', 'content' => { 'key' => { 'ID' => 'SENT1' } })).to eq([event])
      expect(events.call('fromMe' => true, 'wasSentByApi' => true)).to eq([])
    end
  end
end
