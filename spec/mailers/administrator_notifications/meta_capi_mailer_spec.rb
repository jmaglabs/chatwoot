require 'rails_helper'
require Rails.root.join 'spec/mailers/administrator_notifications/shared/smtp_config_shared.rb'

RSpec.describe AdministratorNotifications::MetaCapiMailer do
  include_context 'with smtp config'

  let!(:account) { create(:account) }
  let!(:administrator) { create(:user, :administrator, email: 'admin@example.com', account: account) }
  let(:mail) { described_class.with(account: account).alert('token_invalid', 'Session expired').deliver_now }

  it 'goes to the account administrators with the alert and the link to the Meta page' do
    expect(mail.to).to contain_exactly(administrator.email)
    expect(mail.subject).to eq(I18n.t('meta_capi.alerts.token_invalid.subject'))
    expect(mail.body.encoded).to include('Session expired')
    expect(mail.body.encoded).to include("/app/accounts/#{account.id}/settings/meta")
  end
end
