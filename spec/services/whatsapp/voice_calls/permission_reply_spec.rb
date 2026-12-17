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

    it 'logs the answer and marks the request accepted' do
      request = request_message
      request.update!(source_id: 'wamid.REQ')

      Whatsapp::IncomingMessageWhatsappCloudService.new(inbox: inbox, params: reply_params('wamid.REQ')).perform

      incoming = conversation.messages.incoming.last
      expect(incoming.source_id).to eq('wamid.REPLY')
      expect(incoming.content).to be_present
      data = request.reload.content_attributes['whatsapp_call_permission']
      expect(data).to include('state' => 'accepted', 'expires_at' => 1_767_225_600, 'permanent' => false,
                              'response_source' => 'user_action')
    end

    it 'marks the latest request rejected when the context is unknown' do
      request = request_message
      reply[:response] = 'reject'

      Whatsapp::IncomingMessageWhatsappCloudService.new(inbox: inbox, params: reply_params('wamid.OTHER')).perform

      expect(request.reload.content_attributes.dig('whatsapp_call_permission', 'state')).to eq('rejected')
    end

    it 'builds readable texts' do
      text = described_class.text(account, { interactive: { call_permission_reply: reply } }.with_indifferent_access)
      expect(text).to include(I18n.t('whatsapp_voice_calls.permission.reply.accepted_temporary', until: '').strip.split.first)
    end
  end
end
