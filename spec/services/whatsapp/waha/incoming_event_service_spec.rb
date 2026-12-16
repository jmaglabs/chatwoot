require 'rails_helper'

RSpec.describe Whatsapp::Waha::IncomingEventService do
  let(:channel) { create_waha_channel }
  let(:inbox) { channel.inbox }
  let(:session) { channel.provider_config['session'] }
  let(:contact_chat) { '5511977776666@c.us' }

  def message_event(payload)
    { 'event' => 'message.any', 'session' => session,
      'payload' => { 'id' => "false_#{contact_chat}_MSG1", 'from' => contact_chat, 'to' => '5511988887777@c.us', 'fromMe' => false,
                     'body' => 'Oi, tudo bem?', '_data' => { 'notifyName' => 'Maria Teste' } }.merge(payload) }
  end

  def perform(event)
    described_class.new(channel: channel, event: event).perform
  end

  describe 'messages' do
    it 'creates an incoming text message, its contact and conversation' do
      expect { perform(message_event({})) }.to change(Message, :count).by(1)

      message = inbox.messages.last
      expect(message).to have_attributes(content: 'Oi, tudo bem?', message_type: 'incoming', source_id: "false_#{contact_chat}_MSG1")
      expect(message.sender).to have_attributes(name: 'Maria Teste', phone_number: '+5511977776666')
      expect(message.conversation.contact_inbox.source_id).to eq('5511977776666')
    end

    it 'does not create the same message twice' do
      perform(message_event({}))

      expect { perform(message_event({})) }.not_to change(Message, :count)
    end

    it 'ignores groups, status and broadcasts' do
      expect { perform(message_event('from' => '120363000000000000@g.us')) }.not_to change(Message, :count)
      expect { perform(message_event('from' => 'status@broadcast', 'id' => 'x2')) }.not_to change(Message, :count)
    end

    it 'ignores the echo of messages sent by Chatwoot' do
      event = message_event('fromMe' => true, 'source' => 'api', 'from' => '5511988887777@c.us', 'to' => contact_chat)

      expect { perform(event) }.not_to change(Message, :count)
    end

    it 'mirrors messages typed on the phone as outgoing' do
      event = message_event('fromMe' => true, 'source' => 'app', 'from' => '5511988887777@c.us', 'to' => contact_chat, 'body' => 'Enviado do celular')

      perform(event)

      message = inbox.messages.last
      expect(message).to have_attributes(message_type: 'outgoing', status: 'delivered', content: 'Enviado do celular')
      expect(message.content_attributes['external_echo']).to be true
      expect(message.conversation.contact.phone_number).to eq('+5511977776666')
    end

    it 'resolves the phone of a lid chat through WAHA' do
      lid = '187654321098765@lid'
      lid_request = stub_request(:get, waha_url("/api/#{session}/lids/#{ERB::Util.url_encode(lid)}"))
                    .to_return(status: 200, body: { lid: lid, pn: '5511966665555@c.us' }.to_json, headers: waha_json_headers)

      perform(message_event('from' => lid, 'id' => "false_#{lid}_MSG2"))

      expect(lid_request).to have_been_requested
      contact = inbox.messages.last.sender
      expect(contact.phone_number).to eq('+5511966665555')
      expect(inbox.messages.last.conversation.contact_inbox.source_id).to eq('5511966665555')
    end

    it 'keeps the lid as the contact id while WAHA does not know the phone' do
      lid = '187654321098766@lid'
      stub_request(:get, waha_url("/api/#{session}/lids/#{ERB::Util.url_encode(lid)}"))
        .to_return(status: 404, body: { message: 'not found' }.to_json, headers: waha_json_headers)

      perform(message_event('from' => lid, 'id' => "false_#{lid}_MSG7"))

      message = inbox.messages.last
      expect(message.conversation.contact_inbox.source_id).to eq(lid)
      expect(message.sender).to have_attributes(name: 'Maria Teste', phone_number: nil)
    end

    it 'keeps a contact first seen by phone when it later writes from a lid' do
      perform(message_event({}))
      lid = '187654321098765@lid'
      stub_request(:get, waha_url("/api/#{session}/lids/#{ERB::Util.url_encode(lid)}"))
        .to_return(status: 200, body: { lid: lid, pn: contact_chat }.to_json, headers: waha_json_headers)

      expect { perform(message_event('from' => lid, 'id' => "false_#{lid}_MSG3")) }.not_to change(Contact, :count)
      expect(inbox.messages.last.conversation.contact_inbox.source_id).to eq('5511977776666')
    end

    it 'downloads media only from the configured WAHA files API' do
      download = stub_request(:get, waha_url("/api/files/#{session}/MSG4.jpeg"))
                 .with(headers: { 'X-Api-Key' => WahaSpecHelpers::WAHA_TEST_KEY })
                 .to_return(status: 200, body: 'jpeg-bytes', headers: { 'Content-Type' => 'image/jpeg' })
      event = message_event('id' => 'false_x_MSG4', 'body' => 'Legenda', 'hasMedia' => true,
                            'media' => { 'url' => "http://waha-internal:3000/api/files/#{session}/MSG4.jpeg", 'mimetype' => 'image/jpeg' })

      perform(event)

      expect(download).to have_been_requested
      message = inbox.messages.last
      expect(message.content).to eq('Legenda')
      expect(message.attachments.first).to have_attributes(file_type: 'image')
    end

    it 'keeps the message with a placeholder when the media is not available' do
      event = message_event('id' => 'false_x_MSG5', 'body' => nil, 'hasMedia' => true,
                            'media' => { 'url' => 'https://evil.test/steal.jpeg', 'mimetype' => 'image/jpeg' })

      perform(event)

      message = inbox.messages.last
      expect(message.attachments).to be_empty
      expect(message.content).to eq(I18n.t('conversations.messages.whatsapp.waha_media_unavailable'))
      expect(WebMock).not_to have_requested(:get, 'https://evil.test/steal.jpeg')
    end

    it 'links replies to the quoted message' do
      perform(message_event({}))
      quoted = inbox.messages.last

      perform(message_event('id' => 'false_x_MSG6', 'body' => 'Resposta', 'replyTo' => { 'id' => 'MSG1' }))

      expect(inbox.messages.last.content_attributes).to include('in_reply_to' => quoted.id, 'in_reply_to_external_id' => quoted.source_id)
    end
  end

  describe 'acks' do
    let(:conversation) { create(:conversation, inbox: inbox, account: channel.account) }
    let!(:message) do
      create(:message, conversation: conversation, account: channel.account, inbox: inbox, message_type: :outgoing,
                       status: :sent, source_id: "true_#{contact_chat}_OUT1")
    end

    def ack(ack_value, id: "true_#{contact_chat}_OUT1", ack_name: nil)
      perform({ 'event' => 'message.ack', 'session' => session, 'payload' => { 'id' => id, 'ack' => ack_value, 'ackName' => ack_name } })
    end

    it 'marks the message delivered and then read' do
      ack(2)
      expect(message.reload.status).to eq('delivered')

      ack(3)
      expect(message.reload.status).to eq('read')
    end

    it 'matches acks that use another id format by the short id' do
      ack(4, id: 'true_5511977776666@s.whatsapp.net_OUT1')

      expect(message.reload.status).to eq('read')
    end

    it 'marks the message failed with the ack name' do
      ack(-1, ack_name: 'ERROR')

      expect(message.reload).to have_attributes(status: 'failed', external_error: 'ERROR')
    end
  end

  describe 'session.status' do
    it 'asks for reauthorization when the session fails' do
      perform({ 'event' => 'session.status', 'session' => session, 'payload' => { 'status' => 'FAILED' } })

      expect(channel.reload.provider_config['status']).to eq('FAILED')
      expect(channel.reauthorization_required?).to be true
    end

    it 'stores the linked account when the session works' do
      perform({ 'event' => 'session.status', 'session' => session, 'payload' => { 'status' => 'WORKING' },
                'me' => { 'id' => '5511988887777@c.us', 'pushName' => 'Loja Teste' } })

      expect(channel.reload.provider_config).to include('status' => 'WORKING', 'me_id' => '+5511988887777', 'phone_mismatch' => false)
    end
  end
end
