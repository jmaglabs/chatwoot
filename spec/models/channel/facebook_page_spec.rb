# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join 'spec/models/concerns/reauthorizable_shared.rb'

RSpec.describe Channel::FacebookPage do
  before do
    stub_request(:post, /graph.facebook.com/)
  end

  let(:channel) { create(:channel_facebook_page) }

  it { is_expected.to validate_presence_of(:account_id) }
  # it { is_expected.to validate_uniqueness_of(:page_id).scoped_to(:account_id) }
  it { is_expected.to belong_to(:account) }
  it { is_expected.to have_one(:inbox).dependent(:destroy_async) }

  describe 'concerns' do
    it_behaves_like 'reauthorizable'

    context 'when prompt_reauthorization!' do
      it 'calls channel notifier mail for facebook' do
        admin_mailer = double
        mailer_double = double

        expect(AdministratorNotifications::ChannelNotificationsMailer).to receive(:with).and_return(admin_mailer)
        expect(admin_mailer).to receive(:facebook_disconnect).with(channel.inbox).and_return(mailer_double)
        expect(mailer_double).to receive(:deliver_later)

        channel.prompt_reauthorization!
      end
    end
  end

  it 'has a valid name' do
    expect(channel.name).to eq('Facebook')
  end

  describe 'when the inbox is deleted' do
    let(:profile_url) { 'https://graph.facebook.com/v18.0/me/messenger_profile' }

    before do
      allow(Facebook::Messenger::Subscriptions).to receive(:unsubscribe)
      stub_request(:delete, profile_url)
    end

    it 'takes the menu and the questions off the page, only when they were on' do
      channel.destroy!
      expect(a_request(:delete, profile_url)).not_to have_been_made

      create(:channel_facebook_page, messenger_profile: { enabled: true }).destroy!
      expect(a_request(:delete, profile_url)).to have_been_made.once
    end

    it 'is deleted even when Meta refuses' do
      stub_request(:delete, profile_url).to_return_json(status: 400, body: { error: { code: 100 } })
      channel.update!(messenger_profile: { enabled: true })

      expect { channel.destroy! }.not_to raise_error
    end
  end

  describe '#subscribe' do
    let(:channel) { build(:channel_facebook_page) }

    it 'subscribes to messaging postbacks, to the ads that bring people and to the comments' do
      expect(Facebook::Messenger::Subscriptions).to receive(:subscribe).with(
        hash_including(
          access_token: channel.page_access_token,
          subscribed_fields: include('messaging_postbacks', 'messaging_referrals', 'feed')
        )
      )

      channel.subscribe
    end
  end
end
