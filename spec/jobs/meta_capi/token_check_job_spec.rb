require 'rails_helper'

RSpec.describe MetaCapi::TokenCheckJob do
  include_context 'with the Meta CAPI module on'

  it 'checks only the accounts that saved a token and have the module on' do
    with_token = create(:crm_meta_connection, :configured)
    module_off = create(:crm_meta_connection, :configured)
    create(:crm_meta_connection)
    checked = []
    allow(MetaCapi::Gate).to receive(:module_on?) { |account| account.id != module_off.account_id }
    allow(MetaCapi::TokenCheck).to receive(:new) do |connection|
      checked << connection.id
      instance_double(MetaCapi::TokenCheck, perform: nil)
    end

    described_class.perform_now

    expect(checked).to eq([with_token.id])
  end

  it 'checks nobody and calls nobody while the module is off by default' do
    create(:crm_meta_connection, :configured, enabled: true)
    allow(MetaCapi::Gate).to receive(:module_on?).and_call_original
    allow(MetaCapi::TokenCheck).to receive(:new)

    described_class.perform_now

    expect(MetaCapi::TokenCheck).not_to have_received(:new)
    expect(a_request(:any, /graph\.facebook\.com/)).not_to have_been_made
  end

  it 'checks also an account that only reads ads, with the Conversions API module off' do
    reads_ads = create(:crm_meta_connection, :configured)
    create(:crm_ad_account, account: reads_ads.account)
    allow(MetaCapi::Gate).to receive(:module_on?).and_call_original
    stub_request(:get, 'https://graph.facebook.com/v27.0/me/permissions')
      .to_return(body: { data: [{ permission: 'ads_read', status: 'granted' }] }.to_json)

    expect { described_class.perform_now }.not_to have_enqueued_mail
    expect(reads_ads.reload.ads_permission).to eq('ok')
  end

  it 'goes on to the next account when one check fails' do
    first = create(:crm_meta_connection, :configured)
    second = create(:crm_meta_connection, :configured)
    checked = []
    allow(MetaCapi::TokenCheck).to receive(:new) do |connection|
      checked << connection.id
      raise 'boom' if connection.id == first.id

      instance_double(MetaCapi::TokenCheck, perform: nil)
    end

    expect { described_class.perform_now }.not_to raise_error
    expect(checked).to contain_exactly(first.id, second.id)
  end

  it 'e-mails the admins of an account that sends events when Meta refuses the token' do
    sending = create(:crm_meta_connection, :configured, enabled: true)
    stub_request(:get, 'https://graph.facebook.com/v27.0/me/permissions')
      .to_return(status: 401, body: { error: { message: 'Session expired', code: 190 } }.to_json)

    expect { described_class.perform_now }.to have_enqueued_mail(AdministratorNotifications::MetaCapiMailer, :alert)
    expect(sending.reload).to have_attributes(token_status: 'invalid', alert_kind: 'token_invalid')
  end

  it 'does not e-mail an account with sending off' do
    create(:crm_meta_connection, :configured)
    stub_request(:get, 'https://graph.facebook.com/v27.0/me/permissions')
      .to_return(status: 401, body: { error: { message: 'Session expired', code: 190 } }.to_json)

    expect { described_class.perform_now }.not_to have_enqueued_mail(AdministratorNotifications::MetaCapiMailer, :alert)
  end
end
