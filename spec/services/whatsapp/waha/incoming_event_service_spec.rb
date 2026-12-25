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

    it 'keeps the ad that started the conversation' do
      ad = { 'title' => 'Promo', 'sourceID' => '120', 'sourceURL' => 'https://fb.me/abc' }
      raw = { 'Message' => { 'extendedTextMessage' => { 'contextInfo' => { 'externalAdReply' => ad } } } }

      perform(message_event('_data' => raw))

      expect(inbox.messages.last.content_attributes['referral']).to include('source_id' => '120', 'headline' => 'Promo')
      expect(Message.with_ad_referral.count).to eq(1)
    end

    it 'keeps the push name apart and leaves the name the team gave the contact' do
      perform(message_event({}))
      contact = inbox.messages.last.sender
      contact.update!(name: 'Maria Real')

      perform(message_event('id' => "false_#{contact_chat}_MSG2", '_data' => { 'notifyName' => 'Mari' }))

      expect(contact.reload).to have_attributes(name: 'Maria Real', whatsapp_name: 'Mari')
    end

    it 'does not create the same message twice' do
      perform(message_event({}))

      expect { perform(message_event({})) }.not_to change(Message, :count)
    end

    it 'ignores channels, status and broadcasts' do
      expect { perform(message_event('from' => '120363000000000001@newsletter')) }.not_to change(Message, :count)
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

    it 'mirrors phone messages in the GOWS shape, where the contact stays in "from" and "to" is empty' do
      perform(message_event({}))
      event = message_event('id' => "true_#{contact_chat}_PHONE1", 'fromMe' => true, 'source' => 'app', 'to' => nil,
                            'body' => 'Respondi pelo celular')

      expect { perform(event) }.not_to change(Conversation, :count)

      message = inbox.messages.last
      expect(message).to have_attributes(message_type: 'outgoing', status: 'delivered', content: 'Respondi pelo celular', sender: nil)
      expect(message.content_attributes['external_echo']).to be true
      expect(message.conversation).to eq(inbox.messages.first.conversation)
    end

    it 'starts a conversation when the first message to a contact is typed on the phone' do
      event = message_event('id' => "true_#{contact_chat}_PHONE2", 'fromMe' => true, 'source' => 'app', 'to' => nil, 'body' => 'Oi!')

      expect { perform(event) }.to change(Conversation, :count).by(1)
      expect(inbox.messages.last.conversation.contact.phone_number).to eq('+5511977776666')
    end

    it 'does not send phone messages to WhatsApp again' do
      event = message_event('id' => "true_#{contact_chat}_PHONE3", 'fromMe' => true, 'source' => 'app', 'to' => nil)

      perform_enqueued_jobs { perform(event) }

      expect(WebMock).not_to have_requested(:post, %r{/api/send})
      expect(inbox.messages.last.reload).to have_attributes(status: 'delivered', external_error: nil)
    end

    it 'counts a phone reply as the first human reply' do
      perform(message_event({}))
      conversation = inbox.messages.last.conversation

      perform(message_event('id' => "true_#{contact_chat}_PHONE4", 'fromMe' => true, 'source' => 'app', 'to' => nil, 'body' => 'Já vi'))

      expect(conversation.reload.first_reply_created_at).to be_present
    end

    it 'ignores the echo of a Chatwoot reply that comes back with another id format' do
      perform(message_event({}))
      conversation = inbox.messages.last.conversation
      create(:message, conversation: conversation, account: channel.account, inbox: inbox, message_type: :outgoing,
                       status: :sent, source_id: 'true_5511977776666@c.us_OUT9')

      event = message_event('id' => 'true_187654321098765@lid_OUT9', 'fromMe' => true, 'source' => 'app', 'to' => nil)

      expect { perform(event) }.not_to change(Message, :count)
    end

    it 'ignores protocol messages (edits, deletions, reactions)' do
      edit = message_event('id' => 'false_x_P1', '_data' => { 'Message' => { 'protocolMessage' => { 'type' => 14 } } })
      reaction = message_event('id' => 'false_x_P2', '_data' => { 'Message' => { 'reactionMessage' => { 'text' => 'ok' } } })

      expect { perform(edit) }.not_to change(Message, :count)
      expect { perform(reaction) }.not_to change(Message, :count)
    end

    it 'keeps shared contacts as contact attachments' do
      vcard = "BEGIN:VCARD\nVERSION:3.0\nFN:João Silva\nTEL;type=CELL;waid=5511955554444:+55 11 95555-4444\nEND:VCARD"
      perform(message_event('id' => 'false_x_VC1', 'body' => nil, 'vCards' => [vcard]))

      message = inbox.messages.last
      expect(message.content).to eq('João Silva')
      expect(message.attachments.first).to have_attributes(file_type: 'contact', fallback_title: '5511955554444')
      expect(message.attachments.first.meta).to include('first_name' => 'João Silva')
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

  describe 'groups' do
    let(:group_chat) { '120363000000000000@g.us' }
    let(:member_chat) { '5511955554444@c.us' }

    def group_event(payload = {})
      message_event({ 'id' => "false_#{group_chat}_GRP1_#{member_chat}", 'from' => group_chat, 'participant' => member_chat,
                      'body' => 'Bom dia, grupo!', '_data' => { 'notifyName' => 'Joana Teste' } }.merge(payload))
    end

    def stub_group(subject)
      stub_request(:get, waha_url("/api/#{session}/groups/#{ERB::Util.url_encode(group_chat)}"))
        .to_return(status: 200, body: { id: group_chat, subject: subject }.to_json, headers: waha_json_headers)
    end

    it 'turns a group into one group conversation named after the group, with who wrote each message' do
      stub_group('[TESTE] Grupo Vendas')

      perform(group_event)
      perform(group_event('id' => "false_#{group_chat}_GRP2_5511933332222@c.us", 'participant' => '5511933332222@c.us',
                          'body' => 'Oi!', '_data' => { 'notifyName' => 'Pedro Teste' }))

      conversation = inbox.conversations.sole
      expect(conversation).to have_attributes(group_chat: true, status: 'open')
      expect(conversation.contact_inbox.source_id).to eq(group_chat)
      expect(conversation.contact).to have_attributes(name: '[TESTE] Grupo Vendas', phone_number: nil)
      expect(conversation.contact.additional_attributes).to include('whatsapp_group' => true)
      senders = conversation.messages.order(:id).map { |message| message.content_attributes['group_sender'] }
      expect(senders).to eq([{ 'name' => 'Joana Teste', 'phone' => '+5511955554444' }, { 'name' => 'Pedro Teste', 'phone' => '+5511933332222' }])
      expect(Contact.where(phone_number: %w[+5511955554444 +5511933332222])).to be_empty
    end

    it 'keeps the group number as the name while WAHA cannot tell the name, and renames it later' do
      stub_request(:get, waha_url("/api/#{session}/groups/#{ERB::Util.url_encode(group_chat)}")).to_return(status: 500, body: '{}')

      perform(group_event)
      contact = inbox.conversations.sole.contact
      expect(contact.name).to eq('120363000000000000')

      perform({ 'event' => 'group.v2.update', 'session' => session, 'payload' => { 'group' => { 'id' => group_chat, 'subject' => 'Novo nome' } } })
      expect(contact.reload.name).to eq('Novo nome')
    end

    it 'resolves the phone of a member who writes from a lid, once' do
      stub_group('Grupo')
      lid = '187654321098799@lid'
      lid_request = stub_request(:get, waha_url("/api/#{session}/lids/#{ERB::Util.url_encode(lid)}"))
                    .to_return(status: 200, body: { lid: lid, pn: '5511922221111@c.us' }.to_json, headers: waha_json_headers)
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)

      perform(group_event('participant' => lid, 'id' => 'false_g_L1'))
      perform(group_event('participant' => lid, 'id' => 'false_g_L2'))

      expect(lid_request).to have_been_requested.once
      expect(inbox.messages.order(:id).last.content_attributes['group_sender']).to eq('name' => 'Joana Teste', 'phone' => '+5511922221111')
    end

    it 'mirrors a group message typed on the phone as outgoing, in the GOWS and WEBJS shapes' do
      stub_group('Grupo')
      perform(group_event)

      perform(message_event('id' => 'true_g_PHONE1', 'fromMe' => true, 'source' => 'app', 'from' => group_chat, 'to' => nil,
                            'participant' => '5511988887777@c.us', 'body' => 'Do celular'))
      perform(message_event('id' => 'true_g_PHONE2', 'fromMe' => true, 'source' => 'app', 'from' => '5511988887777@c.us',
                            'to' => group_chat, 'body' => 'Do celular 2'))

      messages = inbox.conversations.sole.messages.order(:id)
      expect(messages.map(&:message_type)).to eq(%w[incoming outgoing outgoing])
      expect(messages.last.content_attributes).not_to have_key('group_sender')
    end

    it 'leaves the AI out of a group conversation' do
      stub_group('Grupo')
      perform(group_event)

      conversation = inbox.conversations.sole
      expect(Crm::AiAgents.contact_ai_blocked?(conversation)).to be true
      expect(conversation.status).to eq('open')
    end
  end

  describe 'edits and deletions' do
    before { perform(message_event({})) }

    let(:incoming) { inbox.messages.last }

    it 'updates the text of an edited message and keeps the previous one' do
      perform({ 'event' => 'message.edited', 'session' => session,
                'payload' => { 'id' => 'false_x_E1', 'fromMe' => false, 'body' => 'Oi, tudo ótimo?', 'editedMessageId' => 'MSG1' } })

      expect(incoming.reload.content).to eq('Oi, tudo ótimo?')
      expect(incoming.content_attributes).to include('is_edited' => true, 'previous_content' => 'Oi, tudo bem?')
    end

    it 'marks a revoked message as deleted' do
      perform({ 'event' => 'message.revoked', 'session' => session,
                'payload' => { 'revokedMessageId' => 'MSG1', 'after' => { 'fromMe' => false } } })

      expect(incoming.reload.content).to eq(I18n.t('conversations.messages.deleted'))
      expect(incoming.content_attributes['deleted']).to be true
    end

    it 'never lets the contact change an outgoing message' do
      outgoing = create(:message, conversation: incoming.conversation, account: channel.account, inbox: inbox,
                                  message_type: :outgoing, content: 'Nossa resposta', source_id: "true_#{contact_chat}_OUT5")

      perform({ 'event' => 'message.edited', 'session' => session,
                'payload' => { 'fromMe' => false, 'body' => 'trocado', 'editedMessageId' => 'OUT5' } })
      perform({ 'event' => 'message.revoked', 'session' => session,
                'payload' => { 'revokedMessageId' => 'OUT5', 'after' => { 'fromMe' => false } } })

      expect(outgoing.reload).to have_attributes(content: 'Nossa resposta')
      expect(outgoing.content_attributes['deleted']).to be_nil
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

  describe 'reactions' do
    let(:message) { inbox.messages.find_by(source_id: "false_#{contact_chat}_MSG1") }
    let(:user) { create(:user, account: channel.account, display_name: 'Ana') }

    before { perform(message_event({})) }

    def react(emoji, id: 'R1', from_me: false, message_id: "false_#{contact_chat}_MSG1")
      perform('event' => 'message.reaction', 'session' => session,
              'payload' => { 'id' => "#{from_me}_#{contact_chat}_#{id}", 'from' => contact_chat, 'fromMe' => from_me,
                             'timestamp' => Time.current.to_f, 'reaction' => { 'text' => emoji, 'messageId' => message_id } })
    end

    def reactions
      message.reactions.reset
      message.reactions_data
    end

    it 'puts, changes and removes the one of the customer without creating anything' do
      expect do
        react('👍')
        expect(reactions).to eq([{ side: 'customer', emoji: '👍', user: nil }])
        react('😂', id: 'R2', message_id: 'false_123456@lid_MSG1')
        expect(reactions.pluck(:emoji)).to eq(['😂'])
        react('', id: 'R3')
        expect(reactions).to eq([])
      end.not_to change(Message, :count)
      expect { react('👍', id: 'R4', message_id: 'false_x_UNKNOWN') }.not_to change(MessageReaction, :count)
    end

    it 'sends one and keeps who reacted when its echo comes back' do
      request = stub_request(:put, waha_url('/api/reaction'))
                .with(headers: { 'X-Api-Key' => WahaSpecHelpers::WAHA_TEST_KEY },
                      body: { session: session, messageId: message.source_id, reaction: '👍' }.to_json)
                .to_return(status: 200, body: { id: "true_#{contact_chat}_OWN1" }.to_json, headers: waha_json_headers)
      MessageReactions::SendService.new(message: message, user: user).react('👍')
      react('👍', id: 'OWN1', from_me: true)

      expect(request).to have_been_requested.once
      expect(reactions).to eq([{ side: 'business', emoji: '👍', user: { id: user.id, name: 'Ana' } }])
      expect(message.reactions.business.first).to be_sent
    end

    it 'removes it with an empty reaction and says when the phone may be disconnected' do
      stub_request(:put, waha_url('/api/reaction')).to_return(status: 200, body: {}.to_json, headers: waha_json_headers)
      service = MessageReactions::SendService.new(message: message, user: user)
      service.react('👍')
      service.remove
      expect(WebMock).to have_requested(:put, waha_url('/api/reaction')).with(body: hash_including('reaction' => '')).once

      stub_request(:put, waha_url('/api/reaction')).to_return(status: 422, body: { message: 'raw' }.to_json, headers: waha_json_headers)
      expect { service.react('👍') }.to raise_error(MessageReactions::Refused, I18n.t('message_reactions.errors.phone_disconnected'))
    end
  end
end
