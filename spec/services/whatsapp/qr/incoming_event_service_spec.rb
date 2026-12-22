require 'rails_helper'

RSpec.describe Whatsapp::Qr::IncomingEventService do
  include_context 'with whatsapp qr providers'

  let!(:channel) { create_qr_channel(provider: 'zapi') }
  let(:inbox) { channel.inbox }

  def perform(event)
    described_class.new(channel: channel, event: event).perform
  end

  def message_event(**attributes)
    { 'type' => 'message', 'id' => 'MSG1', 'chat' => '5511977776666', 'from_me' => false, 'push_name' => 'Cliente Teste',
      'text' => 'Olá' }.merge(attributes.stringify_keys)
  end

  describe 'messages' do
    it 'creates the contact, the conversation and the incoming message' do
      expect { perform(message_event) }.to change(inbox.messages, :count).by(1)

      message = inbox.messages.last
      expect(message).to be_incoming
      expect(message.content).to eq('Olá')
      expect(message.source_id).to eq('MSG1')
      expect(message.sender.name).to eq('Cliente Teste')
      expect(message.sender.phone_number).to eq('+5511977776666')
      expect(message.conversation.contact_inbox.source_id).to eq('5511977776666')
    end

    it 'keeps the push name apart and leaves the name the team gave the contact' do
      perform(message_event)
      contact = inbox.messages.last.sender
      contact.update!(name: 'Cliente Real')

      perform(message_event('id' => 'MSG2', 'push_name' => 'Apelido no Zap'))

      expect(contact.reload).to have_attributes(name: 'Cliente Real', whatsapp_name: 'Apelido no Zap')
    end

    it 'does not create the same message twice' do
      perform(message_event)

      expect { perform(message_event) }.not_to change(inbox.messages, :count)
    end

    it 'shows a message typed on the linked phone as an outgoing echo that is never sent again' do
      perform(message_event)
      perform(message_event('id' => 'OWN1', 'from_me' => true, 'push_name' => nil, 'text' => 'Resposta do celular'))

      message = inbox.messages.find_by(source_id: 'OWN1')
      expect(message).to be_outgoing
      expect(message.status).to eq('delivered')
      expect(message.content_attributes['external_echo']).to be(true)
      expect(message.conversation).to eq(inbox.messages.find_by(source_id: 'MSG1').conversation)
    end

    it 'links a reply to the quoted message' do
      perform(message_event)
      perform(message_event('id' => 'MSG2', 'text' => 'Respondendo', 'reply_to' => 'MSG1'))

      reply = inbox.messages.find_by(source_id: 'MSG2')
      expect(reply.content_attributes['in_reply_to']).to eq(inbox.messages.find_by(source_id: 'MSG1').id)
    end

    it 'attaches downloaded media' do
      stub_request(:get, 'https://files.z-api.test/foto.jpg').to_return(status: 200, body: 'fake image', headers: { 'Content-Type' => 'image/jpeg' })

      perform(message_event('text' => 'Foto', 'media' => { 'kind' => 'image', 'mimetype' => 'image/jpeg',
                                                           'ref' => { 'url' => 'https://files.z-api.test/foto.jpg' } }))

      attachment = inbox.messages.last.attachments.first
      expect(attachment.file_type).to eq('image')
      expect(attachment.file.download).to eq('fake image')
    end

    it 'keeps the message with a note when the media cannot be downloaded' do
      stub_request(:get, 'https://files.z-api.test/audio.ogg').to_return(status: 404)

      perform(message_event('text' => nil, 'media' => { 'kind' => 'audio', 'ref' => { 'url' => 'https://files.z-api.test/audio.ogg' } }))

      message = inbox.messages.last
      expect(message.attachments).to be_empty
      expect(message.content).to eq(I18n.t('conversations.messages.whatsapp.waha_media_unavailable'))
    end

    it 'saves locations and shared contacts' do
      perform(message_event('id' => 'LOC1', 'text' => nil, 'location' => { 'latitude' => -23.5, 'longitude' => -46.6, 'name' => 'Loja' }))
      perform(message_event('id' => 'VC1', 'text' => nil,
                            'vcards' => ["BEGIN:VCARD\nFN:Pessoa Teste\nTEL;waid=5511900002222:+55 11 90000-2222\nEND:VCARD"]))

      location = inbox.messages.find_by(source_id: 'LOC1').attachments.first
      contact = inbox.messages.find_by(source_id: 'VC1').attachments.first
      expect(location).to have_attributes(file_type: 'location', coordinates_lat: -23.5, fallback_title: 'Loja')
      expect(contact).to have_attributes(file_type: 'contact', fallback_title: '5511900002222')
    end

    it 'ignores events without content' do
      expect { perform(message_event('text' => nil)) }.not_to change(inbox.messages, :count)
    end
  end

  describe 'ticks' do
    it 'updates the status of messages sent from Chatwoot' do
      perform(message_event)
      conversation = inbox.conversations.last
      sent = create(:message, inbox: inbox, conversation: conversation, account: inbox.account, message_type: :outgoing, source_id: 'SENT1')

      perform({ 'type' => 'status', 'ids' => ['SENT1'], 'status' => 'read' })

      expect(sent.reload.status).to eq('read')
    end

    it 'stores the error of a failed delivery' do
      perform(message_event)
      sent = create(:message, inbox: inbox, conversation: inbox.conversations.last, account: inbox.account, message_type: :outgoing,
                              source_id: 'SENT2')

      perform({ 'type' => 'status', 'ids' => ['SENT2'], 'status' => 'failed', 'error' => 'Number not on WhatsApp' })

      expect(sent.reload).to have_attributes(status: 'failed', external_error: 'Number not on WhatsApp')
    end
  end

  it 'applies connection changes' do
    perform({ 'type' => 'connection', 'status' => 'STOPPED' })

    expect(channel.reload.provider_config['status']).to eq('STOPPED')
    expect(channel).to be_reauthorization_required
  end

  describe 'reactions' do
    let(:message) { inbox.messages.find_by(source_id: 'MSG1') }
    let(:user) { create(:user, account: channel.account, display_name: 'Ana') }

    before { perform(message_event) }

    def react(emoji, **extra)
      perform({ 'type' => 'reaction', 'id' => 'R1', 'message_id' => 'MSG1', 'from_me' => false, 'emoji' => emoji,
                'reacted_at' => Time.current.to_i }.merge(extra.stringify_keys))
    end

    def reactions
      message.reactions.reset
      message.reactions_data
    end

    it 'puts, changes and removes the one of the customer without creating anything' do
      message.conversation.resolved!

      expect do
        react('❤')
        expect(reactions).to eq([{ side: 'customer', emoji: '❤️', user: nil }])
        react('😂', id: 'R2')
        expect(reactions.pluck(:emoji)).to eq(['😂'])
        react(nil, id: 'R3')
        expect(reactions).to eq([])
      end.not_to change(Message, :count)
      expect(message.conversation.reload).to be_resolved
    end

    it 'ignores a repeated one and one to a message that is not here' do
      react('👍')
      react(nil, id: 'R2')
      react('👍')
      expect(reactions).to eq([])

      expect { react('👍', id: 'R3', message_id: 'UNKNOWN') }.not_to change(MessageReaction, :count)
    end

    it 'takes the one made on the linked phone as the reaction of the company' do
      react('🙏', from_me: true)
      expect(reactions).to eq([{ side: 'business', emoji: '🙏', user: nil }])
    end

    it 'keeps who reacted from here when the echo comes back' do
      stub_request(:post, zapi_url('/send-reaction')).to_return(qr_json({ messageId: 'OWN1' }))
      MessageReactions::SendService.new(message: message, user: user).react('👍')
      react('👍', id: 'OWN1', from_me: true)

      expect(reactions).to eq([{ side: 'business', emoji: '👍', user: { id: user.id, name: 'Ana' } }])
      expect(message.reactions.business.first).to be_sent
    end

    it 'says the phone may be disconnected when the provider does not take it' do
      stub_request(:post, zapi_url('/send-reaction')).to_return(qr_json({ error: 'raw text' }, status: 500))

      expect { MessageReactions::SendService.new(message: message, user: user).react('👍') }
        .to raise_error(MessageReactions::Refused, I18n.t('message_reactions.errors.phone_disconnected'))
      expect(reactions).to eq([])
    end
  end
end
