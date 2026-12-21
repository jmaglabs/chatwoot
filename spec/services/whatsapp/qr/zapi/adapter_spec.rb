require 'rails_helper'

RSpec.describe Whatsapp::Qr::Zapi::Adapter do
  include_context 'with whatsapp qr providers'

  let!(:channel) { create_qr_channel(provider: 'zapi') }
  let(:adapter) { Whatsapp::Qr::Providers.adapter_for(channel) }
  let(:client_token) { { 'Client-Token' => 'fake-zapi-client-token' } }

  it 'points every webhook of the instance at the inbox, including messages sent from the phone' do
    channel

    expect(WebMock).to(have_requested(:put, zapi_url('/update-every-webhooks')).with(headers: client_token) do |request|
      body = JSON.parse(request.body)
      body['notifySentByMe'] == true && body['value'].end_with?("/webhooks/whatsapp_qr/zapi/#{channel.provider_config['webhook_token']}")
    end)
  end

  describe '#connection and #qr_code' do
    it 'reads the connected phone' do
      stub_request(:get, zapi_url('/status')).to_return(qr_json({ connected: true, smartphoneConnected: true }))
      stub_request(:get, zapi_url('/device')).to_return(qr_json({ phone: '5511988887777', name: 'Loja Teste' }))

      expect(adapter.connection(need_me: true)).to eq('status' => 'WORKING', 'me_phone' => '5511988887777', 'me_name' => 'Loja Teste')
    end

    it 'waits for a scan while disconnected and returns the QR code' do
      stub_request(:get, zapi_url('/status')).to_return(qr_json({ connected: false, error: 'You are not connected.' }))
      stub_request(:get, zapi_url('/qr-code/image')).to_return(qr_json({ value: 'data:image/png;base64,UVI=' }))

      expect(adapter.connection).to eq('status' => 'SCAN_QR_CODE')
      expect(adapter.qr_code).to eq('data:image/png;base64,UVI=')
    end

    it 'restarts the instance for new QR codes' do
      restart = stub_request(:get, zapi_url('/restart')).to_return(qr_json({ value: true }))

      adapter.reconnect!

      expect(restart).to have_been_requested
    end
  end

  it 'gives a clear error when the inbox has no instance' do
    channel.update_columns(provider_config: channel.provider_config.except('instance_token_ciphertext')) # rubocop:disable Rails/SkipsModelValidations

    expect { Whatsapp::Qr::Providers.adapter_for(channel.reload).connection }
      .to raise_error(Whatsapp::Qr::Client::NotConfiguredError, 'Z-API instance is missing')
  end

  describe 'sending' do
    it 'sends text with the reply and files as data URIs on their own routes' do
      text = stub_request(:post, zapi_url('/send-text')).with(headers: client_token,
                                                              body: { phone: '5511977776666', message: 'Oi', messageId: 'ABC' }.to_json)
                                                        .to_return(qr_json({ zaapId: 'Z1', messageId: 'SENT1', id: 'SENT1' }))
      document = stub_request(:post, zapi_url('/send-document/pdf'))
                 .with(body: { phone: '5511977776666', document: 'data:application/pdf;base64,UERG', fileName: 'nota.pdf' }.to_json)
                 .to_return(qr_json({ messageId: 'SENT2' }))
      audio = stub_request(:post, zapi_url('/send-audio'))
              .with(body: { phone: '5511977776666', audio: 'data:audio/ogg;base64,QUFB', waveform: true }.to_json)
              .to_return(qr_json({ messageId: 'SENT3' }))

      expect(adapter.send_text('5511977776666', 'Oi', reply_to: 'ABC')).to eq('SENT1')
      expect(adapter.send_media('5511977776666', { kind: 'document', data: 'UERG', mimetype: 'application/pdf', filename: 'nota.pdf' }))
        .to eq('SENT2')
      expect(adapter.send_media('5511977776666', { kind: 'audio', data: 'QUFB', mimetype: 'audio/ogg', filename: 'a.ogg' })).to eq('SENT3')
      expect([text, document, audio]).to all(have_been_requested)
    end

    it 'marks the contact message as read' do
      read = stub_request(:post, zapi_url('/read-message')).with(body: { phone: '5511977776666', messageId: 'IN1' }.to_json)
                                                           .to_return(status: 204)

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
        send = stub_request(:post, zapi_url('/send-location'))
               .with(body: { phone: '5511977776666', title: 'Loja', address: 'Praça da Sé', latitude: '-23.5505000',
                             longitude: '-46.6333000' }.to_json)
               .to_return(qr_json({ messageId: 'LOC1' }))

        place = shared(file_type: :location, coordinates_lat: -23.5505, coordinates_long: -46.6333,
                       meta: { 'name' => 'Loja', 'address' => 'Praça da Sé' })
        expect(adapter.send_location('5511977776666', place)).to eq('LOC1')
        expect(send).to have_been_requested
      end

      it 'sends coordinates only' do
        send = stub_request(:post, zapi_url('/send-location'))
               .with(body: { phone: '5511977776666', title: 'Localização', address: '-23.5505000, -46.6333000', latitude: '-23.5505000',
                             longitude: '-46.6333000' }.to_json)
               .to_return(qr_json({ messageId: 'LOC1' }))

        channel.account.update!(locale: 'pt_BR')
        adapter.send_location('5511977776666', shared(file_type: :location, coordinates_lat: -23.5505, coordinates_long: -46.6333))
        expect(send).to have_been_requested
      end

      it 'sends the contact with only what the agent marked' do
        send = stub_request(:post, zapi_url('/send-contact'))
               .with(body: { phone: '5511977776666', contactName: 'Maria', contactPhone: '5511988887777' }.to_json)
               .to_return(qr_json({ messageId: 'LOC1' }))

        adapter.send_contact('5511977776666', shared(file_type: :contact, fallback_title: '+5511988887777', meta: { 'firstName' => 'Maria' }))
        expect(send).to have_been_requested
      end

      it 'sends name and phone alone, the only fields of the API' do
        send = stub_request(:post, zapi_url('/send-contact'))
               .with(body: { phone: '5511977776666', contactName: 'Maria Souza Lima', contactPhone: '5511988887777' }.to_json)
               .to_return(qr_json({ messageId: 'LOC1' }))

        card = { 'firstName' => 'Maria', 'lastName' => 'Souza Lima', 'waId' => '551188887777', 'email' => 'maria@example.com',
                 'company' => 'Padaria Exemplo' }
        adapter.send_contact('5511977776666', shared(file_type: :contact, fallback_title: '+5511988887777', meta: card))
        expect(send).to have_been_requested
      end
    end
  end

  describe 'webhooks' do
    it 'accepts only calls of the instance of the inbox' do
      expect(adapter.authentic_webhook?({}, { 'instanceId' => WhatsappQrSpecHelpers::ZAPI_TEST_INSTANCE })).to be(true)
      expect(adapter.authentic_webhook?({}, { 'instanceId' => 'OTHERINSTANCE01' })).to be(false)
      expect(adapter.authentic_webhook?({}, {})).to be(false)
    end

    it 'turns a received message into a message event' do
      payload = { 'type' => 'ReceivedCallback', 'instanceId' => WhatsappQrSpecHelpers::ZAPI_TEST_INSTANCE, 'messageId' => 'MSG1',
                  'phone' => '5511977776666', 'fromMe' => false, 'senderName' => 'Cliente Teste', 'text' => { 'message' => 'Olá' },
                  'referenceMessageId' => 'PREV1' }

      expect(adapter.events(payload)).to eq([{ 'type' => 'message', 'id' => 'MSG1', 'chat' => '5511977776666', 'from_me' => false,
                                               'push_name' => 'Cliente Teste', 'text' => 'Olá', 'reply_to' => 'PREV1' }])
    end

    it 'keeps the media link and skips groups and the echo of API sends' do
      image = { 'type' => 'ReceivedCallback', 'messageId' => 'IMG1', 'phone' => '5511977776666',
                'image' => { 'imageUrl' => 'https://files.z-api.test/foto.jpg', 'mimeType' => 'image/jpeg', 'caption' => 'Foto' } }
      group = { 'type' => 'ReceivedCallback', 'messageId' => 'G1', 'phone' => '120363000000000000-group', 'isGroup' => true,
                'text' => { 'message' => 'x' } }
      echo = { 'type' => 'ReceivedCallback', 'messageId' => 'E1', 'phone' => '5511977776666', 'fromMe' => true, 'fromApi' => true,
               'text' => { 'message' => 'x' } }

      expect(adapter.events(image).first).to include('text' => 'Foto', 'media' => {
                                                       'kind' => 'image', 'mimetype' => 'image/jpeg', 'filename' => nil,
                                                       'ref' => { 'url' => 'https://files.z-api.test/foto.jpg' }
                                                     })
      expect(adapter.events(group) + adapter.events(echo)).to be_empty
    end

    it 'turns ticks, failed deliveries and connection changes into events' do
      expect(adapter.events({ 'type' => 'MessageStatusCallback', 'status' => 'READ', 'ids' => ['SENT1'] }))
        .to eq([{ 'type' => 'status', 'ids' => ['SENT1'], 'status' => 'read' }])
      expect(adapter.events({ 'type' => 'DeliveryCallback', 'messageId' => 'SENT2', 'error' => 'Number not on WhatsApp' }))
        .to eq([{ 'type' => 'status', 'ids' => ['SENT2'], 'status' => 'failed', 'error' => 'Number not on WhatsApp' }])
      expect(adapter.events({ 'type' => 'DeliveryCallback', 'messageId' => 'SENT3' })).to be_empty
      expect(adapter.events({ 'type' => 'ConnectedCallback', 'phone' => '5511988887777' }))
        .to eq([{ 'type' => 'connection', 'status' => 'WORKING', 'me_phone' => '5511988887777' }])
      expect(adapter.events({ 'type' => 'DisconnectedCallback' })).to eq([{ 'type' => 'connection', 'status' => 'STOPPED' }])
    end
  end

  it 'downloads media from its https link' do
    stub_request(:get, 'https://files.z-api.test/foto.jpg').to_return(status: 200, body: 'fake image', headers: { 'Content-Type' => 'image/jpeg' })

    file = adapter.download({ 'url' => 'https://files.z-api.test/foto.jpg' }, max_size: 1.megabyte)

    expect(file[:io].read).to eq('fake image')
  end

  it 'has no Super Admin connection test and validates typed instance values' do
    expect(described_class).not_to be_testable
    expect(described_class.valid_instance_value?('ABCD1234')).to be(true)
    expect(described_class.valid_instance_value?('bad id')).to be(false)
    expect(described_class.valid_instance_value?('../x')).to be(false)
  end

  describe 'reactions' do
    it 'reacts to a message of the customer and removes the reaction' do
      react = stub_request(:post, zapi_url('/send-reaction'))
              .with(headers: client_token, body: { phone: '5511977776666', messageId: 'MSG1', reaction: '👍' }.to_json)
              .to_return(qr_json({ zaapId: 'Z1', messageId: 'R1' }))
      remove = stub_request(:post, zapi_url('/send-remove-reaction')).with(body: { phone: '5511977776666', messageId: 'MSG1' }.to_json)
                                                                     .to_return(qr_json({ zaapId: 'Z2', messageId: 'R2' }))

      expect(adapter.send_reaction('5511977776666', 'MSG1', '👍')).to eq('R1')
      expect(adapter.send_reaction('5511977776666', 'MSG1', nil)).to eq('R2')
      expect([react, remove]).to all(have_been_requested.once)
    end

    it 'reads the ones it receives, but not the echo of the ones sent from here' do
      reaction = { 'value' => '😂', 'time' => 1_766_300_000_123, 'reactionBy' => '5511977776666',
                   'referencedMessage' => { 'messageId' => 'SENT1', 'fromMe' => true, 'phone' => '5511977776666' } }
      payload = { 'type' => 'ReceivedCallback', 'messageId' => 'R1', 'phone' => '5511977776666', 'fromMe' => false, 'reaction' => reaction }
      event = { 'type' => 'reaction', 'id' => 'R1:1766300000123', 'message_id' => 'SENT1', 'from_me' => false, 'emoji' => '😂',
                'reacted_at' => 1_766_300_000 }

      expect(adapter.events(payload)).to eq([event])
      expect(adapter.events(payload.merge('reaction' => reaction.merge('value' => '')))).to eq([event.merge('emoji' => nil)])
      expect(adapter.events(payload.merge('fromMe' => true, 'fromApi' => true))).to eq([])
    end
  end
end
