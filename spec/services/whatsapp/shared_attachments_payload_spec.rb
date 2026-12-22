require 'rails_helper'

# What reaches Meta (simulated here) for a location and for a contact.
RSpec.describe Whatsapp::SharedAttachmentsPayload do
  let(:channel) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', validate_provider_config: false, sync_templates: false)
  end
  let(:inbox) { channel.inbox }
  let(:conversation) do
    create(:conversation, account: channel.account, inbox: inbox, contact_inbox: create(:contact_inbox, inbox: inbox, source_id: '5511999998888'))
  end
  let(:customer_message) { create(:message, conversation: conversation, inbox: inbox, account: channel.account, source_id: 'wamid.customer') }
  let(:messages_url) { %r{\Ahttps://graph\.facebook\.com/v[\d.]+/123456789/messages\z} }
  let(:json) { { 'Content-Type' => 'application/json' } }
  let(:base) { { messaging_product: 'whatsapp', to: '5511999998888' } }

  def message_with(attachment, **)
    message = build(:message, conversation: conversation, inbox: inbox, account: channel.account, message_type: :outgoing, content: nil, **)
    message.attachments.build(account_id: channel.account_id, **attachment)
    message.save!
    message
  end

  def location(**)
    message_with({ file_type: :location, coordinates_lat: -23.5505, coordinates_long: 0.00001, fallback_title: 'Loja, Praça da Sé',
                   meta: { name: 'Loja', address: 'Praça da Sé' } }, **)
  end

  def deliver(message)
    Whatsapp::SendOnWhatsappService.new(message: message).perform
    message.reload
  end

  before do
    customer_message
    stub_request(:post, messages_url).to_return(status: 200, body: { messages: [{ id: 'wamid.sent' }] }.to_json, headers: json)
  end

  it 'sends a location' do
    expect(deliver(location).source_id).to eq('wamid.sent')

    expected = base.merge(type: 'location', location: { latitude: '-23.5505000', longitude: '0.0000100', name: 'Loja', address: 'Praça da Sé' })
    expect(a_request(:post, messages_url).with(body: expected.to_json)).to have_been_made.once
  end

  it 'sends only the coordinates when there is no name nor address' do
    deliver(message_with({ file_type: :location, coordinates_lat: 0, coordinates_long: -180 }))

    expected = base.merge(type: 'location', location: { latitude: '0.0000000', longitude: '-180.0000000' })
    expect(a_request(:post, messages_url).with(body: expected.to_json)).to have_been_made.once
  end

  it 'sends a contact with all the data' do
    deliver(message_with({ file_type: :contact, fallback_title: '+5511988887777',
                           meta: { firstName: 'Maria', lastName: 'Souza', contactId: 7, waId: '5511988887777', email: 'maria@example.com',
                                   company: 'Padaria Exemplo' } }))

    expected = base.merge(type: 'contacts', contacts: [{
                            name: { formatted_name: 'Maria Souza', first_name: 'Maria', last_name: 'Souza' },
                            phones: [{ phone: '+5511988887777', wa_id: '5511988887777' }],
                            emails: [{ email: 'maria@example.com' }], org: { company: 'Padaria Exemplo' }
                          }])
    expect(a_request(:post, messages_url).with(body: expected.to_json)).to have_been_made.once
  end

  it 'sends only name and phone when that is all there is' do
    deliver(message_with({ file_type: :contact, fallback_title: '+5511988887777', meta: { firstName: 'Maria', contactId: 7 } }))

    card = { name: { formatted_name: 'Maria', first_name: 'Maria' }, phones: [{ phone: '+5511988887777' }] }
    expected = base.merge(type: 'contacts', contacts: [card])
    expect(a_request(:post, messages_url).with(body: expected.to_json)).to have_been_made.once
  end

  it 'quotes the replied message' do
    deliver(location(content_attributes: { in_reply_to: customer_message.id }))
    expect(a_request(:post, messages_url).with(body: hash_including(type: 'location', context: { message_id: 'wamid.customer' }))).to have_been_made
  end

  it 'shows the error of Meta and sends the same data again on retry' do
    message = location
    stub_request(:post, messages_url).to_return(status: 400, body: { error: { code: 131_009, message: 'Invalid parameter' } }.to_json, headers: json)
    expect(deliver(message)).to have_attributes(status: 'failed', source_id: nil)
    expect(message.external_error).to include('Invalid parameter')

    stub_request(:post, messages_url).to_return(status: 200, body: { messages: [{ id: 'wamid.again' }] }.to_json, headers: json)
    message.update!(status: :sent, content_attributes: {})
    expect(deliver(message)).to have_attributes(status: 'sent', source_id: 'wamid.again')
  end

  it 'keeps preview, webhook, live update and transcript working without a file' do
    contact = message_with({ file_type: :contact, fallback_title: '+5511988887777', meta: { firstName: 'Maria', lastName: '<b>' } })
    place = location
    bare = message_with({ file_type: :location, coordinates_lat: -10.5, coordinates_long: 20.25 })

    [contact, place, bare].each do |message|
      expect(message.webhook_data[:attachments].size).to eq(1)
      expect(message.push_event_data[:attachments].size).to eq(1)
    end
    allow(ConversationReplyMailer).to receive(:new).and_wrap_original do |original|
      original.call.tap { |mailer| allow(mailer).to receive(:smtp_config_set_or_development?).and_return(true) }
    end
    mail = ConversationReplyMailer.with(account: channel.account).conversation_transcript(conversation, 'customer@example.com').message
    body = Nokogiri::HTML(mail.decoded)
    expect(body.text).to include('Contact: Maria <b>, +5511988887777')
    expect(body.css('a').pluck('href')).to include('https://maps.google.com/?q=-23.5505,0.00001', 'https://maps.google.com/?q=-10.5,20.25')
  end
end
