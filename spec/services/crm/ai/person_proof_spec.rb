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
    it 'trusts a channel where the platform says who writes, whatever other sessions the contact has' do
      session(website)

      expect(proven?(session(whatsapp))).to be(true)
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

    it 'trusts a verified identity' do
      session(whatsapp)

      expect(proven?(session(website, hmac_verified: true))).to be(true)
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

  describe '.joined_by_typed_details?' do
    it 'tells an unverified website or API session next to another one', :aggregate_failures do
      chat = session(website)
      expect(described_class.joined_by_typed_details?(contact)).to be(false)

      session(whatsapp)
      expect(described_class.joined_by_typed_details?(contact)).to be(true)

      chat.update!(hmac_verified: true)
      expect(described_class.joined_by_typed_details?(contact)).to be(false)
    end
  end
end
