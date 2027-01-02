require 'rails_helper'

RSpec.describe AccountSystems do
  let(:account) { create(:account) }

  def person(systems: nil, role: :agent)
    create(:user, account: account, role: role).tap do |user|
      user.account_users.find_by(account: account).update!(systems: systems) if systems
    end
  end

  describe 'registry' do
    it 'has the Chat, Social media and Short links, and the Chat takes whatever declares no system' do
      expect(described_class::NAMES).to eq(%w[chat social links])
      expect(described_class::DEFAULT).to eq('chat')
    end

    it 'names every system in en and pt_BR' do
      expect(described_class::NAMES.map { |name| described_class.label(name, locale: :en) }).to eq(['Chat', 'Social media', 'Short links'])
      expect(described_class::NAMES.map { |name| described_class.label(name, locale: :pt_BR) }).to eq(['Chat', 'Redes sociais', 'Links curtos'])
    end

    it 'has the Short links only in an installation with an address for them' do
      with_modified_env(SHORT_LINKS_DOMAIN: nil) do
        expect(described_class.available).to eq(%w[chat social])
        expect(described_class.available?(:links)).to be(false)
        expect(described_class.available?('chat')).to be(true)
      end
      with_modified_env(SHORT_LINKS_DOMAIN: 'go.example.com') do
        expect(described_class.available).to eq(%w[chat social links])
        expect(described_class.available?(:links)).to be(true)
      end
      expect(described_class.available?('unknown')).to be(false)
    end

    it 'follows the names of the events the social media models send' do
      expect(described_class::EVENT_SYSTEMS).to eq(InstagramComment::CABLE_EVENT => 'social', GoogleBusinessReview::CABLE_EVENT => 'social')
      expect(described_class::SHARED_EVENTS).to eq([Events::Types::ACCOUNT_CACHE_INVALIDATED, CrmAiBudgetAlert::CABLE_EVENT])
    end
  end

  describe '.event_system' do
    it 'gives the system of an event, the Chat by default and none for what everyone gets' do
      expect(described_class.event_system(InstagramComment::CABLE_EVENT)).to eq('social')
      expect(described_class.event_system(Events::Types::MESSAGE_CREATED)).to eq('chat')
      expect(described_class.event_system(Events::Types::MESSAGE_CREATED.to_sym)).to eq('chat')
      expect(described_class.event_system(Events::Types::ACCOUNT_CACHE_INVALIDATED)).to be_nil
    end
  end

  describe '.cable_tokens' do
    let(:admin) { person(role: :administrator) }
    let(:both) { person }
    let(:chat_only) { person(systems: %w[chat]) }
    let(:social_only) { person(systems: %w[social]) }
    let(:tokens) { [admin, both, chat_only, social_only].map(&:pubsub_token) + ['contact-token', "account_#{account.id}"] }

    it 'leaves the people without the Chat out of a Chat event' do
      expect(described_class.cable_tokens(tokens, Events::Types::MESSAGE_CREATED, account.id)).to eq(tokens - [social_only.pubsub_token])
    end

    it 'leaves the people without Social media out of its events' do
      described_class::EVENT_SYSTEMS.each_key do |event|
        expect(described_class.cable_tokens(tokens, event, account.id)).to eq(tokens - [chat_only.pubsub_token])
      end
    end

    it 'keeps everyone in what every system needs' do
      described_class::SHARED_EVENTS.each do |event|
        expect(described_class.cable_tokens(tokens, event, account.id)).to eq(tokens)
      end
    end

    it 'goes by the systems the person has in the account of the event' do
      other = create(:account)
      create(:account_user, account: other, user: social_only)

      expect(described_class.cable_tokens(tokens, Events::Types::MESSAGE_CREATED, other.id)).to eq(tokens)
    end

    it 'gives back what it got when there is no one or no account to look at' do
      expect(described_class.cable_tokens([], Events::Types::MESSAGE_CREATED, account.id)).to eq([])
      expect(described_class.cable_tokens(tokens, Events::Types::MESSAGE_CREATED, nil)).to eq(tokens)
    end
  end
end
