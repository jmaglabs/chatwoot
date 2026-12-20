require 'rails_helper'

# "typing…" for the customer only reaches fake WhatsApp servers here (WebMock).
RSpec.describe Crm::AiAgents::CustomerTyping do
  let(:cloud_url) { 'https://graph.facebook.com/v13.0/123456789/messages' }

  def cloud_inbox(on: true)
    channel = create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
    channel.inbox.tap { |inbox| inbox.update!(ai_typing_indicator: on) }
  end

  def conversation_in(inbox, source_id: '5511900000001')
    contact = create(:contact, account: inbox.account)
    contact_inbox = create(:contact_inbox, contact: contact, inbox: inbox, source_id: source_id)
    create(:conversation, account: inbox.account, inbox: inbox, contact: contact, contact_inbox: contact_inbox)
  end

  def customer_message(conversation, source_id)
    create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation,
                     message_type: :incoming, sender: conversation.contact, source_id: source_id)
  end

  describe 'WhatsApp Cloud API' do
    let(:conversation) { conversation_in(cloud_inbox) }

    it 'shows typing on the newest customer message, which Meta also marks as read' do
      customer_message(conversation, 'wamid.OLD')
      customer_message(conversation, 'wamid.NEW')
      request = stub_request(:post, cloud_url).with(
        body: { messaging_product: 'whatsapp', status: 'read', message_id: 'wamid.NEW', typing_indicator: { type: 'text' } }.to_json,
        headers: { 'Authorization' => 'Bearer test_key' }
      ).to_return(status: 200, body: { success: true }.to_json)

      described_class.new(conversation).start

      expect(request).to have_been_made.once
    end

    it 'keeps it on with a new call only after 20 seconds, and has nothing to stop' do
      customer_message(conversation, 'wamid.NEW')
      request = stub_request(:post, cloud_url).to_return(status: 200, body: '{}')
      typing = described_class.new(conversation)

      typing.start
      typing.start
      travel 21.seconds do
        typing.start
        typing.stop
      end

      expect(request).to have_been_made.twice
    end

    it 'does nothing without a customer message from WhatsApp' do
      typing = described_class.new(conversation)

      expect { typing.start }.not_to raise_error
      expect(a_request(:post, cloud_url)).not_to have_been_made
    end

    it 'never stops the answer when Meta refuses or is down' do
      customer_message(conversation, 'wamid.NEW')
      stub_request(:post, cloud_url).to_return(status: 400, body: { error: { message: 'bad' } }.to_json)
      expect { described_class.new(conversation).start }.not_to raise_error

      stub_request(:post, cloud_url).to_timeout
      expect { described_class.new(conversation).start }.not_to raise_error
    end
  end

  describe 'WAHA' do
    let(:inbox) { create_waha_channel.inbox.tap { |item| item.update!(ai_typing_indicator: true) } }
    let(:conversation) { conversation_in(inbox, source_id: '5511900000002') }
    let(:body) { { session: inbox.channel.provider_config['session'], chatId: '5511900000002@c.us' } }

    it 'starts typing and stops it when nothing went out' do
      start = stub_request(:post, waha_url('/api/startTyping')).with(body: body.to_json).to_return(status: 201, body: '{}')
      stop = stub_request(:post, waha_url('/api/stopTyping')).with(body: body.to_json).to_return(status: 201, body: '{}')
      typing = described_class.new(conversation)

      typing.start
      typing.stop
      typing.stop

      expect([start, stop]).to all(have_been_made.once)
    end

    it 'never stops the answer when WAHA fails' do
      stub_request(:post, waha_url('/api/startTyping')).to_return(status: 500, body: '{}')

      expect { described_class.new(conversation).start }.not_to raise_error
    end
  end

  it 'sends nothing when the inbox has it off, the default' do
    expect(Inbox.new.ai_typing_indicator).to be(false)
    conversation = conversation_in(cloud_inbox(on: false))
    customer_message(conversation, 'wamid.NEW')

    described_class.new(conversation).start

    expect(a_request(:any, /graph\.facebook\.com/)).not_to have_been_made
  end

  it 'sends nothing on channels without it' do
    inbox = create(:inbox, ai_typing_indicator: true)
    conversation = create(:conversation, account: inbox.account, inbox: inbox)

    expect(described_class.supported?(inbox)).to be(false)
    expect(described_class.supported?(create(:channel_whatsapp, sync_templates: false, validate_provider_config: false).inbox)).to be(false)
    expect { described_class.new(conversation).start }.not_to raise_error
    expect(a_request(:any, //)).not_to have_been_made
  end
end
