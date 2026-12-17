require 'rails_helper'

RSpec.describe MetaCapi::SilenceCheckJob do
  include_context 'with the Meta CAPI module on'

  let(:connection) { create(:crm_meta_connection, :configured, enabled: true) }

  it 'alerts when the account had events and none reached Meta in 7 days' do
    create(:crm_conversion_event, account: connection.account, status: 'failed')
    create(:crm_conversion_event, account: connection.account, status: 'skipped', skip_reason: 'no_dataset')

    expect { described_class.perform_now }.to have_enqueued_mail(AdministratorNotifications::MetaCapiMailer, :alert)
    expect(connection.reload).to have_attributes(alert_kind: 'silence')
    expect(connection.alert_message).to include('2')
  end

  it 'stays quiet when an event was sent' do
    create(:crm_conversion_event, account: connection.account, status: 'failed')
    create(:crm_conversion_event, account: connection.account, status: 'sent', sent_at: 1.day.ago)

    expect { described_class.perform_now }.not_to have_enqueued_mail(AdministratorNotifications::MetaCapiMailer, :alert)
  end

  it 'does not count events without an ad click' do
    create(:crm_conversion_event, account: connection.account, status: 'skipped', skip_reason: 'no_click')

    described_class.perform_now

    expect(connection.reload.alert_kind).to be_nil
  end

  it 'skips accounts with sending off' do
    connection.update!(enabled: false)
    create(:crm_conversion_event, account: connection.account, status: 'failed')

    described_class.perform_now

    expect(connection.reload.alert_kind).to be_nil
  end
end
