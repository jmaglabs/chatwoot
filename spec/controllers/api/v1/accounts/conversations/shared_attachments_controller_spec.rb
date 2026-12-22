require 'rails_helper'

RSpec.describe 'Conversation shared attachment API', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end
  let(:inbox) { channel.inbox }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: create(:contact, account: account), assignee: agent) }
  let(:url) { "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/shared_attachment" }
  let(:window_message) { conversation.messages.incoming.first }
  let(:headers) { agent.create_new_auth_token }
  let(:place) { { latitude: -23.5505, longitude: -46.6333, name: 'Loja do centro', address: 'Praça da Sé, São Paulo' } }
  let(:maria) do
    create(:contact, account: account, name: 'Maria Souza Lima', phone_number: '+5511988887777', email: 'maria@example.com',
                     additional_attributes: { company_name: 'Padaria Exemplo' })
  end

  def error_for(key, **)
    I18n.t("shared_attachments.errors.#{key}", **)
  end

  def expect_refused(key, **)
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['error']).to eq(error_for(key, **))
    expect(conversation.messages.outgoing).to be_empty
  end

  before do
    create(:inbox_member, inbox: inbox, user: agent)
    create(:message, account: account, inbox: inbox, conversation: conversation, sender: conversation.contact, message_type: :incoming)
  end

  describe 'GET' do
    it 'tells what the inbox can send and what blocks it' do
      get url, headers: headers, as: :json
      expect(response.parsed_body).to eq('can_reply' => true, 'kinds' => %w[location contact], 'contact_extras' => %w[email company],
                                         'blocked_reason' => nil)

      CrmSendSetting.create!(account: account, paused: true)
      get url, headers: headers, as: :json
      expect(response.parsed_body['blocked_reason']).to eq('account_paused')
    end

    it 'offers nothing on a channel without native support' do
      channel.update_columns(provider: 'default') # rubocop:disable Rails/SkipsModelValidations
      get url, headers: headers, as: :json
      expect(response.parsed_body['kinds']).to eq([])

      post "#{url}/location", params: place, headers: headers, as: :json
      expect_refused('not_supported')
    end

    it 'refuses who is not in the inbox' do
      outsider = create(:user, account: account, role: :agent)
      get url, headers: outsider.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'POST location' do
    it 'creates the message and sends it through the common job' do
      expect { post "#{url}/location", params: place, headers: headers, as: :json }.to have_enqueued_job(SendReplyJob)

      expect(response).to have_http_status(:ok)
      message = conversation.messages.outgoing.last
      expect(message).to have_attributes(sender: agent, content: nil)
      expect(message.attachments.first).to have_attributes(
        file_type: 'location', coordinates_lat: -23.5505, coordinates_long: -46.6333,
        fallback_title: 'Loja do centro, Praça da Sé, São Paulo', meta: { 'name' => 'Loja do centro', 'address' => 'Praça da Sé, São Paulo' }
      )
      expect(response.parsed_body['attachments'].first).to include('file_type' => 'location', 'coordinates_lat' => -23.5505)
    end

    it 'accepts the limits and coordinates only' do
      post "#{url}/location", params: { latitude: '-90', longitude: '180' }, headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      attachment = conversation.messages.outgoing.last.attachments.first
      expect(attachment).to have_attributes(coordinates_lat: -90.0, coordinates_long: 180.0, fallback_title: nil)
    end

    [{ latitude: 90.1 }, { latitude: -91 }, { longitude: 180.5 }, { longitude: -181 }, { latitude: '' }, { longitude: 'abc' }, { latitude: 'NaN' }]
      .each do |change|
      it "refuses #{change}" do
        post "#{url}/location", params: place.merge(change), headers: headers, as: :json
        expect_refused('coordinates_invalid')
      end
    end

    it 'refuses with the 24-hour window closed' do
      window_message.update!(created_at: 25.hours.ago)
      post "#{url}/location", params: place, headers: headers, as: :json
      expect_refused('outside_window')
    end

    it 'refuses while the sends of the account are paused' do
      CrmSendSetting.create!(account: account, paused: true)
      post "#{url}/location", params: place, headers: headers, as: :json
      expect_refused('account_paused')
    end

    it 'refuses a contact in the blacklist with the reason of the blacklist', :aggregate_failures do
      ContactBlacklist.add!(conversation.contact)
      post "#{url}/location", params: place, headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq(I18n.t('contact_blacklist.errors.message'))
      post "#{url}/contacts", params: { contact_ids: [maria.id] }, headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(conversation.messages.outgoing).to be_empty
    end
  end

  describe 'POST contacts' do
    it 'sends name and phone by default, one message per contact, in the chosen order' do
      joao = create(:contact, account: account, name: 'João', phone_number: '+5511977776666')
      post "#{url}/contacts", params: { contact_ids: [joao.id, maria.id, joao.id] }, headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['payload'].size).to eq(2)
      attachments = conversation.messages.outgoing.order(:id).flat_map(&:attachments)
      expect(attachments.map(&:fallback_title)).to eq(['+5511977776666', '+5511988887777'])
      expect(attachments.map(&:meta)).to eq(
        [{ 'firstName' => 'João', 'contactId' => joao.id }, { 'firstName' => 'Maria', 'lastName' => 'Souza Lima', 'contactId' => maria.id }]
      )
    end

    it 'adds the email and the company only when asked' do
      post "#{url}/contacts", params: { contact_ids: [maria.id], include_email: true, include_company: true }, headers: headers, as: :json

      expect(conversation.messages.outgoing.last.attachments.first.meta).to include('email' => 'maria@example.com', 'company' => 'Padaria Exemplo')
    end

    it 'adds the WhatsApp number only when the contact already wrote on WhatsApp' do
      link = create(:contact_inbox, contact: maria, inbox: inbox, source_id: '551188887777')
      theirs = create(:conversation, account: account, inbox: inbox, contact: maria, contact_inbox: link)
      post "#{url}/contacts", params: { contact_ids: [maria.id] }, headers: headers, as: :json
      expect(conversation.messages.outgoing.last.attachments.first.meta).not_to have_key('waId')

      create(:message, account: account, inbox: inbox, conversation: theirs, sender: maria, message_type: :incoming)
      post "#{url}/contacts", params: { contact_ids: [maria.id] }, headers: headers, as: :json
      expect(conversation.messages.outgoing.last.attachments.first.meta['waId']).to eq('551188887777')
    end

    it 'never keeps the email nor the company on Z-API, that has no place for them' do
      channel.update_columns(provider: 'zapi') # rubocop:disable Rails/SkipsModelValidations
      post "#{url}/contacts", params: { contact_ids: [maria.id], include_email: true, include_company: true }, headers: headers, as: :json

      expect(conversation.messages.outgoing.last.attachments.first.meta.keys).to contain_exactly('firstName', 'lastName', 'contactId')
      get url, headers: headers, as: :json
      expect(response.parsed_body['contact_extras']).to eq([])
    end

    it 'refuses a contact of another account and sends none' do
      other = create(:contact, account: create(:account), phone_number: '+5511911112222')
      post "#{url}/contacts", params: { contact_ids: [maria.id, other.id] }, headers: headers, as: :json
      expect_refused('contact_not_found')
    end

    it 'refuses a contact without a phone' do
      ana = create(:contact, account: account, name: 'Ana', phone_number: nil)
      post "#{url}/contacts", params: { contact_ids: [maria.id, ana.id] }, headers: headers, as: :json
      expect_refused('contact_without_phone', name: 'Ana')
    end

    it 'refuses an empty list and more than the limit' do
      post "#{url}/contacts", params: { contact_ids: [] }, headers: headers, as: :json
      expect_refused('contacts_required')

      post "#{url}/contacts", params: { contact_ids: (1..11).to_a }, headers: headers, as: :json
      expect_refused('too_many_contacts', max: 10)
    end

    it 'refuses with the 24-hour window closed' do
      window_message.update!(created_at: 25.hours.ago)
      post "#{url}/contacts", params: { contact_ids: [maria.id] }, headers: headers, as: :json
      expect_refused('outside_window')
    end

    it 'refuses who cannot see the contacts, who still can send a location' do
      role = create(:custom_role, account: account, permissions: %w[conversation_manage conversation_reply])
      agent.account_users.find_by(account: account).update!(custom_role: role)

      post "#{url}/contacts", params: { contact_ids: [maria.id] }, headers: headers, as: :json
      expect(response).to have_http_status(:unauthorized)
      expect(conversation.messages.outgoing).to be_empty

      post "#{url}/location", params: place, headers: headers, as: :json
      expect(response).to have_http_status(:ok)
    end
  end

  describe 'POST map_link' do
    let(:short) { 'https://maps.app.goo.gl/AbC123' }
    let(:full) { 'https://www.google.com/maps/place/Loja/@-23.55,-46.63,17z' }

    it 'opens a short link of Google Maps' do
      stub_request(:get, short).to_return(status: 302, headers: { location: full })
      post "#{url}/map_link", params: { url: short }, headers: headers, as: :json
      expect(response.parsed_body).to eq('url' => full)
    end

    it 'refuses any other address without opening it' do
      post "#{url}/map_link", params: { url: 'https://169.254.169.254/latest' }, headers: headers, as: :json
      expect_refused('map_link_invalid')
    end
  end
end
