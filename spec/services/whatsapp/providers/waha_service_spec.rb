require 'rails_helper'

RSpec.describe Whatsapp::Providers::WahaService do
  let(:channel) { create_waha_channel }
  let(:session) { channel.provider_config['session'] }
  let(:service) { described_class.new(whatsapp_channel: channel) }
  let(:conversation) { create(:conversation, inbox: channel.inbox, account: channel.account) }
  let(:chat_id) { '5511977776666@c.us' }

  def build_message(attributes = {})
    create(:message, { conversation: conversation, account: channel.account, inbox: channel.inbox, message_type: :outgoing,
                       content: 'Olá' }.merge(attributes))
  end

  describe '#send_message' do
    it 'sends text with the reply id and returns the WhatsApp id' do
      original = build_message(message_type: :incoming, source_id: 'false_5511977776666@c.us_ORIGINAL')
      message = build_message(content_attributes: { in_reply_to: original.id })
      request = stub_request(:post, waha_url('/api/sendText'))
                .with(headers: { 'X-Api-Key' => WahaSpecHelpers::WAHA_TEST_KEY },
                      body: { session: session, chatId: chat_id, reply_to: original.source_id, text: 'Olá' }.to_json)
                .to_return(status: 201, body: { id: { _serialized: 'true_5511977776666@c.us_NEWID' } }.to_json, headers: waha_json_headers)

      expect(service.send_message(chat_id, message)).to eq('true_5511977776666@c.us_NEWID')
      expect(request).to have_been_requested
    end

    it 'turns a phone source id into a WAHA chat id' do
      request = stub_request(:post, waha_url('/api/sendText'))
                .with { |req| JSON.parse(req.body)['chatId'] == chat_id }
                .to_return(status: 201, body: { id: 'x' }.to_json, headers: waha_json_headers)

      service.send_message('5511977776666', build_message)

      expect(request).to have_been_requested
    end

    it 'builds the id from the message key of NOWEB and GOWS responses' do
      stub_request(:post, waha_url('/api/sendText'))
        .to_return(status: 201, body: { key: { id: 'KEYID' } }.to_json, headers: waha_json_headers)

      expect(service.send_message(chat_id, build_message)).to eq("true_#{chat_id}_KEYID")
    end

    it 'sends interactive options as a numbered list' do
      message = build_message(content: 'Escolha', content_type: 'input_select',
                              content_attributes: { items: [{ title: 'Sim', value: 's' }, { title: 'Não', value: 'n' }] })
      request = stub_request(:post, waha_url('/api/sendText'))
                .with { |req| JSON.parse(req.body)['text'] == "Escolha\n1. Sim\n2. Não" }
                .to_return(status: 201, body: { id: 'x' }.to_json, headers: waha_json_headers)

      service.send_message(chat_id, message)

      expect(request).to have_been_requested
    end

    it 'sends a location with the name and the address in the title' do
      message = build_message(content: nil)
      message.attachments.create!(account_id: channel.account_id, file_type: :location, coordinates_lat: -23.5505, coordinates_long: -46.6333,
                                  meta: { name: 'Loja', address: 'Praça da Sé' })
      request = stub_request(:post, waha_url('/api/sendLocation'))
                .with(body: { session: session, chatId: chat_id, latitude: -23.5505, longitude: -46.6333, title: 'Loja, Praça da Sé' }.to_json)
                .to_return(status: 201, body: { id: 'true_loc' }.to_json, headers: waha_json_headers)

      expect(service.send_message(chat_id, message.reload)).to eq('true_loc')
      expect(request).to have_been_requested
    end

    it 'sends a contact as a vCard' do
      message = build_message(content: nil)
      message.attachments.create!(account_id: channel.account_id, file_type: :contact, fallback_title: '+5511988887777',
                                  meta: { firstName: 'Maria', waId: '551188887777' })
      vcard = "BEGIN:VCARD\nVERSION:3.0\nN:;Maria;;;\nFN:Maria\nTEL;type=CELL;type=VOICE;waid=551188887777:+5511988887777\nEND:VCARD"
      request = stub_request(:post, waha_url('/api/sendContactVcard'))
                .with(body: { session: session, chatId: chat_id, contacts: [{ vcard: vcard }] }.to_json)
                .to_return(status: 201, body: { id: 'true_card' }.to_json, headers: waha_json_headers)

      expect(service.send_message(chat_id, message.reload)).to eq('true_card')
      expect(request).to have_been_requested
    end

    it 'sends an image as base64 with its caption' do
      message = build_message(content: 'Foto')
      message.attachments.create!(account_id: channel.account_id, file_type: :image,
                                  file: { io: StringIO.new('png-bytes'), filename: 'foto.png', content_type: 'image/png' })
      request = stub_request(:post, waha_url('/api/sendImage'))
                .with do |req|
                  body = JSON.parse(req.body)
                  body['caption'] == 'Foto' &&
                    body['file'] == { 'mimetype' => 'image/png', 'filename' => 'foto.png', 'data' => Base64.strict_encode64('png-bytes') }
                end
                .to_return(status: 201, body: { id: 'true_img' }.to_json, headers: waha_json_headers)

      expect(service.send_message(chat_id, message.reload)).to eq('true_img')
      expect(request).to have_been_requested
    end

    it 'sends audio as a converted voice note without caption' do
      message = build_message(content: nil)
      message.attachments.create!(account_id: channel.account_id, file_type: :audio,
                                  file: { io: StringIO.new('ogg-bytes'), filename: 'audio.ogg', content_type: 'audio/ogg' })
      request = stub_request(:post, waha_url('/api/sendVoice'))
                .with do |req|
                  body = JSON.parse(req.body)
                  body['convert'] == true && !body.key?('caption') && body['file']['mimetype'] == 'audio/ogg; codecs=opus'
                end
                .to_return(status: 201, body: { id: 'true_voice' }.to_json, headers: waha_json_headers)

      expect(service.send_message(chat_id, message.reload)).to eq('true_voice')
      expect(request).to have_been_requested
    end

    it 'marks the message as failed when WAHA rejects it' do
      message = build_message
      stub_request(:post, waha_url('/api/sendText'))
        .to_return(status: 422, body: { message: 'Session is not WORKING' }.to_json, headers: waha_json_headers)

      expect(service.send_message(chat_id, message)).to be_nil
      expect(message.reload.status).to eq('failed')
      expect(message.external_error).to eq('WAHA returned HTTP 422: Session is not WORKING')
    end
  end

  it 'marks templates as failed because WhatsApp Web has none' do
    message = build_message

    expect(service.send_template(chat_id, {}, message)).to be_nil
    expect(message.reload.status).to eq('failed')
  end

  it 'validates against the Super Admin settings' do
    expect(service.validate_provider_config?).to be true

    stub_waha_config(api_key: nil)
    expect(service.validate_provider_config?).to be false
  end
end
