require 'rails_helper'

RSpec.describe Whatsapp::Qr::SessionService do
  include_context 'with whatsapp qr providers'

  let!(:channel) { create_qr_channel(provider: 'evolution', phone_number: '+5511988887777') }
  let(:instance) { channel.provider_config['instance'] }
  let(:service) { described_class.new(channel) }

  def stub_state(state)
    stub_request(:get, qr_url('evolution', "/instance/connectionState/#{instance}")).to_return(qr_json({ instance: { state: state } }))
  end

  def stub_owner(jid)
    stub_request(:get, qr_url('evolution', '/instance/fetchInstances')).with(query: { instanceName: instance })
                                                                       .to_return(qr_json([{ ownerJid: jid, profileName: 'Loja Teste' }]))
  end

  it 'returns the state with the QR code while waiting for a scan' do
    stub_state('connecting')
    stub_request(:get, qr_url('evolution', "/instance/connect/#{instance}")).to_return(qr_json({ base64: 'UVI=' }))

    expect(service.state).to include(status: 'SCAN_QR_CODE', connected: false, qr_code: 'data:image/png;base64,UVI=')
  end

  it 'stores the connected phone and flags a different number' do
    stub_state('open')
    stub_owner('5511900001111@s.whatsapp.net')

    state = service.state

    expect(state).to include(status: 'WORKING', connected: true, me_phone: '+5511900001111', me_name: 'Loja Teste', phone_mismatch: true)
    expect(channel.reload.provider_config['status']).to eq('WORKING')
  end

  it 'asks for reauthorization when the phone disconnects and clears it once connected again' do
    stub_state('close')
    service.state
    expect(channel.reload).to be_reauthorization_required

    stub_state('open')
    stub_owner('5511988887777@s.whatsapp.net')
    described_class.new(channel).state
    expect(channel.reload).not_to be_reauthorization_required
    expect(channel.provider_config['phone_mismatch']).to be(false)
  end

  it 'sets the instance up again when it was removed on the provider' do
    stub_request(:get, qr_url('evolution', "/instance/connectionState/#{instance}"))
      .to_return(qr_json({}, status: 404)).then.to_return(qr_json({ instance: { state: 'connecting' } }))
    stub_request(:get, qr_url('evolution', "/instance/connect/#{instance}")).to_return(qr_json({ base64: 'UVI=' }))
    WebMock.reset_executed_requests!

    service.reconnect!

    expect(WebMock).to have_requested(:post, qr_url('evolution', '/instance/create'))
  end

  it 'asks the provider for a new QR code when the instance is closed' do
    stub_state('close')
    connect = stub_request(:get, qr_url('evolution', "/instance/connect/#{instance}")).to_return(qr_json({ base64: 'UVI=' }))

    service.reconnect!

    expect(connect).to have_been_requested.at_least_once
  end

  it 'logs the phone out' do
    logout = stub_request(:delete, qr_url('evolution', "/instance/logout/#{instance}")).to_return(qr_json({}))
    stub_state('close')

    expect(service.disconnect!).to include(status: 'STOPPED')
    expect(logout).to have_been_requested
  end

  it 'keeps the last provider error for the inbox screen and raises it' do
    stub_request(:get, qr_url('evolution', "/instance/connectionState/#{instance}")).to_return(qr_json({ message: 'Unauthorized' }, status: 401))

    expect { service.state }.to raise_error(Whatsapp::Qr::Client::Error)
    expect(channel.reload.provider_config['last_error']).to eq('Evolution API returned HTTP 401: Unauthorized')
  end

  it 'builds the webhook URL from FRONTEND_URL and the inbox token' do
    expect(service.webhook_url).to eq("https://chat.example.test/webhooks/whatsapp_qr/evolution/#{channel.provider_config['webhook_token']}")
  end

  it 'ignores unknown statuses' do
    service.apply_status!('SOMETHING')

    expect(channel.reload.provider_config['status']).to eq('SCAN_QR_CODE')
  end
end
