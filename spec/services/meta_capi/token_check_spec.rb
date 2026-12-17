require 'rails_helper'

RSpec.describe MetaCapi::TokenCheck do
  let(:connection) { create(:crm_meta_connection, :configured, token_status: 'unchecked') }
  let(:url) { 'https://graph.facebook.com/v27.0/me/permissions' }

  def permissions(*names)
    { data: names.map { |name| { permission: name, status: 'granted' } } + [{ permission: 'ads_read', status: 'declined' }] }.to_json
  end

  it 'marks ok when the token has both WhatsApp permissions' do
    stub_request(:get, url).to_return(status: 200, body: permissions('whatsapp_business_management', 'whatsapp_business_manage_events'))

    outcome = described_class.new(connection).perform

    expect(outcome.status).to eq('ok')
    expect(connection.reload).to have_attributes(token_status: 'ok', token_error: nil)
    expect(connection.token_checked_at).to be_present
  end

  it 'lists the missing permissions' do
    stub_request(:get, url).to_return(status: 200, body: permissions('whatsapp_business_management'))

    outcome = described_class.new(connection).perform

    expect(outcome.missing).to eq(['whatsapp_business_manage_events'])
    expect(connection.reload).to have_attributes(token_status: 'missing_permission', token_error: 'whatsapp_business_manage_events')
  end

  it 'marks invalid when Meta refuses the token' do
    stub_request(:get, url).to_return(status: 400, body: { error: { message: 'Session has expired', code: 190 } }.to_json)

    described_class.new(connection).perform

    expect(connection.reload).to have_attributes(token_status: 'invalid', token_error: 'Session has expired')
  end

  it 'marks error when Meta does not answer' do
    stub_request(:get, url).to_timeout

    described_class.new(connection).perform

    expect(connection.reload.token_status).to eq('error')
  end

  it 'does not call Meta without a token' do
    connection = create(:crm_meta_connection)

    expect(described_class.new(connection).perform.status).to eq('missing')
    expect(a_request(:any, /graph\.facebook\.com/)).not_to have_been_made
  end
end
