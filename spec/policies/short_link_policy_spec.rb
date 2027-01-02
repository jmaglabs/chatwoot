# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ShortLinkPolicy, type: :policy do
  subject(:policy) { described_class }

  let(:account) { create(:account) }
  let(:link) { create(:short_link, account: account) }
  let(:administrator) { create(:user, :administrator, account: account) }
  let(:with_links) { person_with('chat', 'links') }
  let(:without_links) { person_with('chat', 'social') }
  let(:every_action) { %i[index? show? create? update? destroy? report? campaigns?] }

  def person_with(*systems)
    create(:user, account: account).tap { |user| user.account_users.first.update!(systems: systems) }
  end

  def context_of(user)
    { user: user, account: account, account_user: user.account_users.find_by(account: account) }
  end

  def allowed(context)
    every_action.select { |action| described_class.new(context, link).public_send(action) }
  end

  context 'when the installation has an address for the links' do
    around { |example| with_modified_env(SHORT_LINKS_DOMAIN: 'go.example.com') { example.run } }

    it 'opens everything to an administrator and to who has the system' do
      expect(allowed(context_of(administrator))).to eq(every_action)
      expect(allowed(context_of(with_links))).to eq(every_action)
    end

    it 'opens nothing to who does not have the system' do
      expect(allowed(context_of(without_links))).to be_empty
    end

    it 'opens nothing to a bot or an integration: it is not a person of the account' do
      expect(allowed({ user: create(:agent_bot, account: account), account: account, account_user: nil })).to be_empty
    end
  end

  context 'when the installation has no address for the links' do
    around { |example| with_modified_env(SHORT_LINKS_DOMAIN: nil) { example.run } }

    it 'opens nothing to anyone' do
      people = with_modified_env(SHORT_LINKS_DOMAIN: 'go.example.com') { [administrator, with_links] }
      link_of_before = with_modified_env(SHORT_LINKS_DOMAIN: 'go.example.com') { link }

      people.each do |user|
        expect(every_action.select { |action| described_class.new(context_of(user), link_of_before).public_send(action) }).to be_empty
      end
    end
  end
end
