require 'rails_helper'

RSpec.describe Whatsapp::Qr::Evolution::Adapter do
  include_context 'with whatsapp qr providers'

  let!(:channel) { create_qr_channel(provider: 'evolution') }
  let(:instance) { channel.provider_config['instance'] }
  let(:adapter) { Whatsapp::Qr::Providers.adapter_for(channel) }

  def evolution(path)
    qr_url('evolution', path)
  end

  describe 'instance setup' do
    it 'goes on when the instance already exists from an earlier try' do
      stub_request(:post, evolution('/instance/create'))
        .to_return(qr_json({ response: { message: ['This name "x" is already in use.'] } }, status: 403))
      webhook = stub_request(:post, evolution("/webhook/set/#{instance}"))
                .with(body: hash_including('webhook' => hash_including('url' => 'https://chat.example.test/webhooks/x')))
                .to_return(qr_json({}))

      adapter.setup!(webhook_url: 'https://chat.example.test/webhooks/x', webhook_secret: 'secret')

      expect(webhook).to have_been_requested
    end

    it 'raises other errors' do
      stub_request(:post, evolution('/instance/create')).to_return(qr_json({ message: 'Unauthorized' }, status: 401))

      expect { adapter.setup!(webhook_url: 'https://chat.example.test/x', webhook_secret: 's') }
        .to raise_error(Whatsapp::Qr::Client::Error, 'Evolution API returned HTTP 401: Unauthorized')
    end
  end

  describe '#connection and #qr_code' do
    it 'maps the states and reads the owner of an open instance' do
      stub_request(:get, evolution("/instance/connectionState/#{instance}")).to_return(qr_json({ instance: { state: 'open' } }))
      stub_request(:get, evolution('/instance/fetchInstances')).with(query: { instanceName: instance })
                                                               .to_return(qr_json([{ ownerJid: '5511988887777@s.whatsapp.net',
                                                                                     profileName: 'Loja Teste' }]))

      expect(adapter.connection(need_me: true)).to eq('status' => 'WORKING', 'me_phone' => '5511988887777', 'me_name' => 'Loja Teste')
    end

    it 'reports a removed instance as missing' do
      stub_request(:get, evolution("/instance/connectionState/#{instance}")).to_return(qr_json({}, status: 404))

      expect(adapter.connection).to eq('status' => 'MISSING')
    end

    it 'returns the QR code as a data URI' do
      stub_request(:get, evolution("/instance/connect/#{instance}")).to_return(qr_json({ base64: 'data:image/png;base64,UVI=', code: 'x' }))

      expect(adapter.qr_code).to eq('data:image/png;base64,UVI=')
    end
  end

  describe 'sending' do
    it 'sends text with the reply' do
      send = stub_request(:post, evolution("/message/sendText/#{instance}"))
             .with(body: { number: '5511977776666', text: 'Oi', quoted: { key: { id: 'ABC' } } }.to_json)
             .to_return(qr_json({ key: { id: 'SENT1' } }, status: 201))

      expect(adapter.send_text('5511977776666', 'Oi', reply_to: 'ABC')).to eq('SENT1')
      expect(send).to have_been_requested
    end

    it 'sends audio as a voice note and other files as media' do
      audio = stub_request(:post, evolution("/message/sendWhatsAppAudio/#{instance}"))
              .with(body: { number: '5511977776666', audio: 'QUFB' }.to_json).to_return(qr_json({ key: { id: 'A1' } }))
      media = stub_request(:post, evolution("/message/sendMedia/#{instance}")).with do |request|
        body = JSON.parse(request.body)
        body.values_at('mediatype', 'mimetype', 'media', 'fileName', 'caption') == ['document', 'application/pdf', 'UERG', 'nota.pdf', 'Segue']
      end.to_return(qr_json({ key: { id: 'D1' } }))

      expect(adapter.send_media('5511977776666', { kind: 'audio', data: 'QUFB', mimetype: 'audio/ogg', filename: 'a.ogg' })).to eq('A1')
      expect(adapter.send_media('5511977776666', { kind: 'document', data: 'UERG', mimetype: 'application/pdf', filename: 'nota.pdf',
                                                   caption: 'Segue' })).to eq('D1')
      expect([audio, media]).to all(have_been_requested)
    end

    it 'marks the contact message as read' do
      read = stub_request(:post, evolution("/chat/markMessageAsRead/#{instance}"))
             .with(body: { readMessages: [{ remoteJid: '5511977776666@s.whatsapp.net', fromMe: false, id: 'IN1' }] }.to_json)
             .to_return(qr_json({}, status: 201))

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
        send = stub_request(:post, evolution("/message/sendLocation/#{instance}"))
               .with(body: { number: '5511977776666', latitude: -23.5505, longitude: -46.6333, name: 'Loja', address: 'Praça da Sé' }.to_json)
               .to_return(qr_json({ key: { id: 'LOC1' } }, status: 201))

        place = shared(file_type: :location, coordinates_lat: -23.5505, coordinates_long: -46.6333,
                       meta: { 'name' => 'Loja', 'address' => 'Praça da Sé' })
        expect(adapter.send_location('5511977776666', place)).to eq('LOC1')
        expect(send).to have_been_requested
      end

      it 'sends coordinates only' do
        send = stub_request(:post, evolution("/message/sendLocation/#{instance}"))
               .with(body: { number: '5511977776666', latitude: -23.5505, longitude: -46.6333, name: '', address: '' }.to_json)
               .to_return(qr_json({ key: { id: 'LOC1' } }, status: 201))

        adapter.send_location('5511977776666', shared(file_type: :location, coordinates_lat: -23.5505, coordinates_long: -46.6333))
        expect(send).to have_been_requested
      end

      it 'sends the contact with only what the agent marked' do
        send = stub_request(:post, evolution("/message/sendContact/#{instance}"))
               .with(body: { number: '5511977776666', contact: [{ fullName: 'Maria', phoneNumber: '+5511988887777' }] }.to_json)
               .to_return(qr_json({ key: { id: 'LOC1' } }, status: 201))

        adapter.send_contact('5511977776666', shared(file_type: :contact, fallback_title: '+5511988887777', meta: { 'firstName' => 'Maria' }))
        expect(send).to have_been_requested
      end

      it 'sends the email, the company and the known WhatsApp number' do
        send = stub_request(:post, evolution("/message/sendContact/#{instance}"))
               .with(body: { number: '5511977776666', contact: [{ fullName: 'Maria Souza Lima', wuid: '551188887777', phoneNumber: '+5511988887777',
                                                                  organization: 'Padaria Exemplo', email: 'maria@example.com' }] }.to_json)
               .to_return(qr_json({ key: { id: 'LOC1' } }, status: 201))

        card = { 'firstName' => 'Maria', 'lastName' => 'Souza Lima', 'waId' => '551188887777', 'email' => 'maria@example.com',
                 'company' => 'Padaria Exemplo' }
        adapter.send_contact('5511977776666', shared(file_type: :contact, fallback_title: '+5511988887777', meta: card))
        expect(send).to have_been_requested
      end
    end
  end

  describe 'webhooks' do
    let(:headers) { { 'X-Chatwoot-Webhook-Secret' => channel.provider_config['webhook_secret'] } }

    it 'accepts only the secret header of the inbox and its own instance' do
      expect(adapter.authentic_webhook?(headers, { 'instance' => instance })).to be(true)
      expect(adapter.authentic_webhook?(headers, { 'instance' => 'cw_other' })).to be(false)
      expect(adapter.authentic_webhook?({ 'X-Chatwoot-Webhook-Secret' => 'wrong' }, { 'instance' => instance })).to be(false)
      expect(adapter.authentic_webhook?({}, { 'instance' => instance })).to be(false)
    end

    it 'queues only the event, the instance and the data, never the API key' do
      payload = { 'event' => 'messages.upsert', 'instance' => instance, 'data' => {}, 'apikey' => 'fake-instance-key', 'server_url' => 'x' }

      expect(adapter.queued_payload(payload).keys).to eq(%w[event instance data])
    end

    it 'turns a text message into a message event' do
      payload = { 'event' => 'messages.upsert', 'data' => {
        'key' => { 'id' => 'MSG1', 'remoteJid' => '5511977776666@s.whatsapp.net', 'fromMe' => false },
        'pushName' => 'Cliente Teste', 'messageType' => 'conversation', 'message' => { 'conversation' => 'Olá' }
      } }

      expect(adapter.events(payload)).to eq([{ 'type' => 'message', 'id' => 'MSG1', 'chat' => '5511977776666', 'from_me' => false,
                                               'push_name' => 'Cliente Teste', 'text' => 'Olá' }])
    end

    it 'uses the phone behind a lid and keeps a reference to download the media' do
      payload = { 'event' => 'MESSAGES_UPSERT', 'data' => {
        'key' => { 'id' => 'IMG1', 'remoteJid' => '123456789012345@lid', 'remoteJidAlt' => '5511977776666@s.whatsapp.net', 'fromMe' => false },
        'messageType' => 'imageMessage', 'message' => { 'imageMessage' => { 'mimetype' => 'image/jpeg', 'caption' => 'Foto' } },
        'contextInfo' => { 'stanzaId' => 'PREV1' }
      } }

      event = adapter.events(payload).first
      expect(event).to include('chat' => '5511977776666', 'text' => 'Foto', 'reply_to' => 'PREV1')
      expect(event['media']).to include('kind' => 'image', 'mimetype' => 'image/jpeg')
      expect(event.dig('media', 'ref', 'key', 'id')).to eq('IMG1')
    end

    it 'skips groups and a reaction without its message' do
      group = { 'event' => 'messages.upsert', 'data' => { 'key' => { 'id' => 'G1', 'remoteJid' => '120363000000000000@g.us' },
                                                          'message' => { 'conversation' => 'x' } } }
      reaction = { 'event' => 'messages.upsert', 'data' => { 'key' => { 'id' => 'R1', 'remoteJid' => '5511977776666@s.whatsapp.net' },
                                                             'messageType' => 'reactionMessage', 'message' => {} } }

      expect(adapter.events(group) + adapter.events(reaction)).to be_empty
    end

    it 'turns ticks and connection changes into events' do
      status = { 'event' => 'messages.update', 'data' => { 'keyId' => 'SENT1', 'fromMe' => true, 'status' => 'READ' } }
      connection = { 'event' => 'connection.update', 'data' => { 'state' => 'open', 'wuid' => '5511988887777@s.whatsapp.net' } }

      expect(adapter.events(status)).to eq([{ 'type' => 'status', 'ids' => ['SENT1'], 'status' => 'read' }])
      expect(adapter.events(connection)).to eq([{ 'type' => 'connection', 'status' => 'WORKING', 'me_phone' => '5511988887777',
                                                  'me_name' => nil }])
    end
  end

  it 'downloads media through the API, within the size limit' do
    stub_request(:post, evolution("/chat/getBase64FromMediaMessage/#{instance}"))
      .to_return(qr_json({ base64: Base64.strict_encode64('fake image'), mimetype: 'image/jpeg', fileName: 'foto.jpg' }))

    file = adapter.download({ 'key' => { 'id' => 'IMG1' } }, max_size: 1.megabyte)

    expect(file[:io].read).to eq('fake image')
    expect(file).to include(content_type: 'image/jpeg', filename: 'foto.jpg')
    expect { adapter.download({ 'key' => {} }, max_size: 2) }.to raise_error(Whatsapp::Qr::Client::Error, 'Media too large')
  end

  it 'checks the Super Admin URL and key by listing the instances' do
    settings = Whatsapp::Qr::Settings.for('evolution')
    stub_request(:get, evolution('/instance/fetchInstances')).to_return(qr_json([{}, {}, {}]))

    expect(described_class.test_connection(settings)).to eq(I18n.t('super_admin.whatsapp_qr.test.instances', count: 3))
  end

  describe 'reactions' do
    it 'reacts to a message of the customer and removes the reaction' do
      key = { id: 'MSG1', remoteJid: '5511977776666@s.whatsapp.net', fromMe: false }
      react = stub_request(:post, evolution("/message/sendReaction/#{instance}")).with(body: { key: key, reaction: '👍' }.to_json)
                                                                                 .to_return(qr_json({ key: { id: 'R1' } }, status: 201))
      remove = stub_request(:post, evolution("/message/sendReaction/#{instance}")).with(body: { key: key, reaction: '' }.to_json)
                                                                                  .to_return(qr_json({ key: { id: 'R2' } }, status: 201))

      expect(adapter.send_reaction('5511977776666', 'MSG1', '👍')).to eq('R1')
      expect(adapter.send_reaction('5511977776666', 'MSG1', nil)).to eq('R2')
      expect([react, remove]).to all(have_been_requested.once)
    end

    it 'reads the ones it receives' do
      payload = lambda do |text|
        { 'event' => 'messages.upsert',
          'data' => { 'key' => { 'id' => 'R1', 'remoteJid' => '5511977776666@s.whatsapp.net', 'fromMe' => false },
                      'messageType' => 'reactionMessage', 'messageTimestamp' => 1_766_300_000,
                      'message' => { 'reactionMessage' => { 'text' => text, 'key' => { 'id' => 'SENT1', 'fromMe' => true } } } } }
      end
      event = { 'type' => 'reaction', 'id' => 'R1', 'message_id' => 'SENT1', 'from_me' => false, 'emoji' => '❤️', 'reacted_at' => 1_766_300_000 }

      expect(adapter.events(payload.call('❤️'))).to eq([event])
      expect(adapter.events(payload.call(''))).to eq([event.merge('emoji' => nil)])
    end
  end
end
