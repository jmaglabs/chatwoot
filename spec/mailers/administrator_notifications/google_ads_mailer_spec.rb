require 'rails_helper'
require Rails.root.join 'spec/mailers/administrator_notifications/shared/smtp_config_shared.rb'

RSpec.describe AdministratorNotifications::GoogleAdsMailer do
  include_context 'with smtp config'

  let!(:account) { create(:account) }
  let!(:administrator) { create(:user, :administrator, email: 'admin@example.com', account: account) }
  let(:mail) { described_class.with(account: account).alert('ads_stopped', 'Conecte de novo').deliver_now }

  it 'goes to the account administrators with the alert and the link to the Google Ads page' do
    expect(mail.to).to contain_exactly(administrator.email)
    expect(mail.subject).to eq(I18n.t('google_ads.alerts.ads_stopped.subject'))
    expect(mail.body.encoded).to include('Conecte de novo')
    expect(mail.body.encoded).to include("/app/accounts/#{account.id}/settings/google-ads")
  end
end
