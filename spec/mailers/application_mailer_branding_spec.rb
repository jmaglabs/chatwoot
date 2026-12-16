require 'rails_helper'
require Rails.root.join 'spec/mailers/administrator_notifications/shared/smtp_config_shared.rb'

RSpec.describe ApplicationMailer do
  include_context 'with smtp config'

  let(:account) { create(:account) }

  describe '.branding_config' do
    after { Current.reset }

    it 'keeps the installation brand by default' do
      Current.account = account

      expect(described_class.branding_config['BRAND_NAME']).to eq(GlobalConfig.get_value('BRAND_NAME'))
    end

    it 'drops the brand name when the account disables branding' do
      account.enable_features!('disable_branding')
      Current.account = account

      expect(described_class.branding_config['BRAND_NAME']).to eq('')
    end
  end

  describe 'email footer' do
    before do
      create(:user, :administrator, account: account)
      stub_request(:post, /graph.facebook.com/)
    end

    let(:inbox) { create(:inbox, channel: create(:channel_facebook_page, account: account), account: account) }
    let(:mail) { AdministratorNotifications::ChannelNotificationsMailer.with(account: account).facebook_disconnect(inbox).deliver_now }

    it 'shows who sent the email' do
      expect(mail.body.encoded).to include('This email was sent by')
    end

    it 'hides the footer for an account with branding disabled' do
      account.enable_features!('disable_branding')

      expect(mail.body.encoded).not_to include('This email was sent by')
    end
  end
end
