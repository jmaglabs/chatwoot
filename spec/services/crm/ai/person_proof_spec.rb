require 'rails_helper'

RSpec.describe Crm::Ai::PersonProof do
  include_context 'with Twilio voice encryption'

  let(:account) { create(:account) }
  let(:contact) { create(:contact, account: account, email: 'ana@example.com', phone_number: '+5511988887777') }
  let(:whatsapp) { create(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false).inbox }
  let(:email) { create(:channel_email, account: account).inbox }
  let(:website) { create(:inbox, account: account) }
  let(:api) { create(:channel_api, account: account).inbox }
  let(:phone) { create(:channel_twilio_voice, account: account).inbox }

  def session(inbox, **)
    create(:contact_inbox, contact: contact, inbox: inbox, **)
  end

  def proven?(contact_inbox, **)
    conversation = create(:conversation, account: account, inbox: contact_inbox.inbox, contact: contact, contact_inbox: contact_inbox, **)
    described_class.proven?(Conversation.find(conversation.id))
  end

  describe '.proven?' do
    it 'trusts a channel where the platform says who writes, next to an email too', :aggregate_failures do
      session(email, source_id: 'ana@example.com')

      expect(proven?(session(whatsapp))).to be(true)
      expect(described_class.proven?(Conversation.last)).to be(true)
    end

    it 'trusts nobody in a contact that also has a website or API session, verified or not', :aggregate_failures do
      mobile = session(whatsapp)
      chat = session(website, hmac_verified: true)

      expect(proven?(mobile)).to be(false)
      expect(proven?(chat)).to be(false)
    end

    it 'lists every channel type of the app in one of the rules' do
      types = Rails.root.glob('app/models/channel/*.rb').map { |file| "Channel::#{file.basename('.rb').to_s.camelize}" }

      expect(described_class::PLATFORM_CHANNELS + described_class::TYPED_CHANNELS + ['Channel::Email', 'Channel::TwilioVoice'])
        .to match_array(types)
    end

    it 'trusts an email only while the answer goes back to the address that wrote', :aggregate_failures do
      expect(proven?(session(email, source_id: 'Ana@example.com'))).to be(true)
      expect(proven?(session(email, source_id: 'outra@example.com'))).to be(false)
    end

    it 'does not trust who only typed the details, or a caller number, next to another session', :aggregate_failures do
      session(whatsapp)

      [website, api, phone].each { |inbox| expect(proven?(session(inbox))).to be(false) }
    end

    it 'trusts the only session of a contact born with it, but not one that found an older contact', :aggregate_failures do
      expect(proven?(session(website))).to be(true)

      contact.update!(created_at: 1.day.ago)
      expect(described_class.proven?(Conversation.last)).to be(false)
    end

    it 'never trusts a group, a public tweet or a conversation without a contact', :aggregate_failures do
      twitter = create(:inbox, account: account, channel: create(:channel_twitter_profile, account: account))

      expect(proven?(session(whatsapp), group_chat: true)).to be(false)
      expect(proven?(session(twitter), additional_attributes: { type: 'tweet' })).to be(false)
      expect(described_class.proven?(Conversation.new(account: account))).to be(false)
      expect(described_class.proven?(nil)).to be(false)
    end
  end

  describe '.one_person?' do
    def one_person?
      described_class.one_person?(Contact.find(contact.id))
    end

    it 'takes the browsers of the same verified identity as one', :aggregate_failures do
      session(website, hmac_verified: true)
      other = session(website, hmac_verified: true)
      expect(one_person?).to be(true)

      other.update!(hmac_verified: false)
      expect(one_person?).to be(false)
    end

    it 'says no forever after typed details joined two contacts', :aggregate_failures do
      session(whatsapp)
      expect(one_person?).to be(true)

      described_class.typed_join(contact)
      described_class.typed_address(contact)
      contact.save!
      expect(one_person?).to be(false)
    end

    it 'keeps trusting the addresses from before an email or phone was typed, but no new one', :aggregate_failures do
      contact.update!(created_at: 9.days.ago, typed_link_at: 1.day.ago)
      session(whatsapp, source_id: '5511988887777', created_at: 5.days.ago)
      expect(one_person?).to be(true)

      second = create(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false).inbox
      session(second, source_id: '5511988887777')
      expect(one_person?).to be(true)

      session(email, source_id: 'ana@example.com')
      expect(one_person?).to be(false)
    end

    it 'takes a contact made by a form as one person while only one address writes', :aggregate_failures do
      contact.update!(created_at: 1.day.ago, typed_link_at: 1.day.ago)
      session(whatsapp, source_id: '5511988887777')
      expect(one_person?).to be(true)

      session(email, source_id: 'ana@example.com')
      expect(one_person?).to be(false)
    end
  end

  # Every place that writes an email or phone nobody proved.
  describe 'typed details' do
    before { contact.update!(created_at: 9.days.ago) }

    it 'are remembered when the API finds a contact by them, and not when a platform does', :aggregate_failures do
      attributes = { name: 'Ana', email: 'ana@example.com' }
      ContactInboxWithContactBuilder.new(inbox: email, source_id: 'ana@example.com', contact_attributes: attributes).perform
      expect(contact.reload.typed_link_at).to be_nil

      ContactInboxWithContactBuilder.new(inbox: api, contact_attributes: attributes).perform
      expect(contact.reload.typed_link_at).to eq(described_class::ALWAYS)
    end

    it 'are remembered when the API makes a contact with them', :aggregate_failures do
      named, reachable = [{ name: 'Bia' }, { name: 'Bia', email: 'bia@example.com' }].map do |attributes|
        ContactInboxWithContactBuilder.new(inbox: api, contact_attributes: attributes).perform.contact.reload
      end

      expect(named.typed_link_at).to be_nil
      expect(reachable.typed_link_at).to be_within(1.minute).of(Time.current)
    end

    it 'are remembered when a form fills the contact, and not when it brings nothing new', :aggregate_failures do
      contact.update!(phone_number: nil)
      resolve = ->(fields) { Contact.transaction { Crm::LeadSources::ContactResolver.new(account, fields).perform } }

      expect(resolve.call(email: 'ana@example.com', name: 'Ana').typed_link_at).to be_nil
      expect(resolve.call(email: 'ana@example.com', phone: '+5511977776666').typed_link_at).to be_present
      expect(resolve.call(email: 'bia@example.com', phone: '+5511966665555').typed_link_at).to be_present
      expect(resolve.call(email: 'caio@example.com').typed_link_at).to be_nil
    end

    it 'are remembered when the customer tells them to a chatbot', :aggregate_failures do
      fields = Crm::Chatbots::Fields.new(create(:conversation, account: account, contact: contact))

      fields.save('contact.name', 'Ana Lima')
      expect(contact.reload.typed_link_at).to be_nil

      fields.save('contact.email', 'outra@example.com')
      expect(contact.reload).to have_attributes(email: 'outra@example.com', typed_link_at: be_present)
    end
  end
end
