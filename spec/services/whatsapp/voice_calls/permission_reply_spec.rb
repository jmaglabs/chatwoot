require 'rails_helper'

# "Podemos ligar?" button message: sending the request and reading the customer's reply.
describe Whatsapp::VoiceCalls::PermissionReply do
  let!(:channel) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).tap do |ch|
      ch.update!(provider_config: ch.provider_config.merge('receive_voice_calls' => true, 'make_voice_calls' => true))
    end
  end
  let(:inbox) { channel.inbox }
  let(:account) { inbox.account }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:contact) { create(:contact, account: account) }
  let(:contact_inbox) { create(:contact_inbox, inbox: inbox, contact: contact, source_id: '5511999990000') }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: contact_inbox) }
  let(:messages_url) { "https://graph.facebook.com/v22.0/#{channel.provider_config['phone_number_id']}/messages" }

  after { Redis::Alfred.scan_each(match: 'MESSAGE_SOURCE_KEY::*') { |key| Redis::Alfred.delete(key) } }

  def request_message
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, sender: agent,
                     content: 'Podemos te ligar?',
                     content_attributes: { 'whatsapp_call_permission' => { 'type' => 'request', 'state' => 'pending' } })
  end

  describe 'sending' do
    before do
      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, sender: contact)
    end

    it 'sends the interactive call_permission_request message' do
      stub = stub_request(:post, messages_url)
             .with(body: hash_including(
               'to' => '5511999990000', 'type' => 'interactive',
               'interactive' => { 'type' => 'call_permission_request', 'action' => { 'name' => 'call_permission_request' },
                                  'body' => { 'text' => 'Podemos te ligar?' } }
             ))
             .to_return(status: 200, body: { messages: [{ id: 'wamid.REQ' }] }.to_json, headers: { 'Content-Type' => 'application/json' })

      message = request_message
      Whatsapp::SendOnWhatsappService.new(message: message).perform

      expect(stub).to have_been_made
      expect(message.reload.source_id).to eq('wamid.REQ')
    end
  end

  describe 'customer reply' do
    let(:reply) { { response: 'accept', is_permanent: false, expiration_timestamp: '1767225600', response_source: 'user_action' } }

    def reply_params(context_id)
      {
        phone_number: channel.phone_number, object: 'whatsapp_business_account',
        entry: [{ changes: [{ value: {
          contacts: [{ profile: { name: 'Maria' }, wa_id: '5511999990000' }],
          messages: [{ from: '5511999990000', id: 'wamid.REPLY', timestamp: '1767000000', context: { from: 'x', id: context_id },
                       interactive: { type: 'call_permission_reply', call_permission_reply: reply } }]
        } }] }]
      }.with_indifferent_access
    end

    def receive_reply(context_id = 'wamid.REQ')
      Whatsapp::IncomingMessageWhatsappCloudService.new(inbox: inbox, params: reply_params(context_id)).perform
    end

    def notice
      Message.find_by(source_id: 'wamid.REPLY')
    end

    before { contact.update!(name: 'Maria Teste') }

    it 'logs the answer as a system notice and marks the request accepted' do
      request = request_message
      request.update!(source_id: 'wamid.REQ')

      receive_reply

      expect(conversation.messages.incoming).to be_empty
      expect(notice).to have_attributes(message_type: 'activity', conversation_id: conversation.id, sender: nil)
      expect(notice.content).to eq('Maria Teste allowed calls from the business until 31/12 21:00')
      data = request.reload.content_attributes['whatsapp_call_permission']
      expect(data).to include('type' => 'request', 'state' => 'accepted', 'expires_at' => 1_767_225_600, 'permanent' => false,
                              'response_source' => 'user_action', 'response_source_id' => 'wamid.REPLY')
    end

    it 'still finds the request, not the notice, for the call panel' do
      request = request_message
      receive_reply

      expect(described_class.last_request(conversation)).to eq(request)
    end

    it 'marks the latest request rejected when the context is unknown' do
      request = request_message
      reply[:response] = 'reject'

      receive_reply('wamid.OTHER')

      expect(request.reload.content_attributes.dig('whatsapp_call_permission', 'state')).to eq('rejected')
      expect(notice.content).to eq('Maria Teste declined calls from the business')
    end

    it 'does not repeat the notice when Meta sends the event again' do
      request_message
      receive_reply
      Redis::Alfred.scan_each(match: 'MESSAGE_SOURCE_KEY::*') { |key| Redis::Alfred.delete(key) }

      expect { receive_reply }.not_to change(Message, :count)
    end

    it 'does not open the 24 hour window' do
      request_message
      receive_reply

      expect(conversation.reload.can_reply?).to be(false)
    end

    it 'keeps the window the last customer message opened' do
      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, sender: contact)
      request_message
      receive_reply

      expect(conversation.reload.can_reply?).to be(true)
      travel_to(25.hours.from_now) { expect(Conversation.find(conversation.id).can_reply?).to be(false) }
    end

    it 'does not count as unread or as a customer waiting' do
      request_message
      conversation.update!(waiting_since: nil, agent_last_seen_at: 1.minute.ago)
      receive_reply

      expect(conversation.reload.unread_incoming_messages).to be_empty
      expect(conversation.waiting_since).to be_nil
    end

    it 'does not run "message created" automations nor greet the customer' do
      request_message
      inbox.update!(greeting_enabled: true, greeting_message: 'Hello')
      create(:automation_rule, account: account, event_name: 'message_created', conditions: [],
                               actions: [{ action_name: 'add_label', action_params: ['auto'] }])

      perform_enqueued_jobs(except: SendReplyJob) { receive_reply }

      expect(conversation.reload.label_list).to be_empty
      expect(conversation.messages.template).to be_empty
    end

    it 'goes to the resolved conversation without reopening it or creating another one' do
      request_message.update!(source_id: 'wamid.REQ')
      conversation.resolved!

      expect { receive_reply }.not_to change(Conversation, :count)
      expect(notice.conversation).to eq(conversation)
      expect(conversation.reload).to be_resolved
    end

    it 'creates a conversation only for a contact that has none' do
      contact_inbox

      expect { receive_reply }.to change(Conversation, :count).by(1)
      expect(notice).to have_attributes(message_type: 'activity', conversation: contact_inbox.conversations.last)
    end

    it 'prefers the open conversation to the resolved one with the request' do
      request_message.update!(source_id: 'wamid.REQ')
      conversation.resolved!
      open_conversation = create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: contact_inbox)

      receive_reply

      expect(notice.conversation).to eq(open_conversation)
    end

    it 'notifies the assignee and who asked for the permission' do
      assignee = create(:user, account: account, role: :agent)
      [agent, assignee].each { |user| create(:inbox_member, inbox: inbox, user: user) }
      conversation.update!(assignee: assignee)
      request_message
      receive_reply

      Messages::NewMessageNotificationService.new(message: notice).perform

      expect(assignee.notifications.where(secondary_actor: notice).pluck(:notification_type)).to eq(['assigned_conversation_new_message'])
      requester_notification = agent.notifications.find_by(secondary_actor: notice)
      expect(requester_notification.push_message_title).to eq("Reply to the call request in conversation (##{conversation.display_id})")
    end

    describe 'texts' do
      def text
        described_class.text(account, { interactive: { call_permission_reply: reply } }.with_indifferent_access, contact)
      end

      it 'follows the account language' do
        account.update!(locale: 'pt_BR')
        expect(text).to eq('Maria Teste permitiu ligações da empresa até 31/12 21:00')
        reply[:is_permanent] = true
        expect(text).to eq('Maria Teste permitiu ligações da empresa (sem prazo)')
        reply[:response] = 'reject'
        expect(text).to eq('Maria Teste recusou ligações da empresa')
      end

      it 'does not say the customer declined when Meta removed the permission' do
        reply.merge!(response: 'reject', response_source: 'automatic')
        expect(text).to eq("WhatsApp removed the business's permission to call Maria Teste")
      end

      it 'uses the phone number for a contact without a name' do
        contact.update!(name: '', phone_number: '+5511999990000')
        expect(text).to start_with('+5511999990000 allowed')
      end
    end
  end
end
