require 'rails_helper'

RSpec.describe Whatsapp::VoiceCalls::SipStatus do
  def payload_of(sip)
    described_class.new({ 'calling' => { 'status' => 'ENABLED', 'sip' => sip }.compact }).payload
  end

  it 'reads the server names, with or without the app id' do
    servers = [{ 'app_id' => 1, 'hostname' => 'sip.example.com', 'port' => 5061 }, { 'hostname' => 'sip2.example.com' }, {}]

    expect(payload_of({ 'status' => 'ENABLED', 'servers' => servers })).to eq(enabled: true, servers: %w[sip.example.com sip2.example.com])
  end

  it 'is on even when Meta does not tell the server' do
    expect(payload_of({ 'status' => 'ENABLED' })).to eq(enabled: true, servers: [])
  end

  it 'is off when Meta sends nothing about SIP' do
    expect(payload_of(nil)).to eq(enabled: false, servers: [])
    [nil, {}, [], { 'calling' => nil }].each { |settings| expect(described_class.new(settings)).not_to be_enabled }
  end

  it 'is off when only stored servers are left' do
    expect(described_class.new({ 'calling' => { 'sip' => { 'status' => 'DISABLED', 'servers' => [{ 'hostname' => 'sip.example.com' }] } } }))
      .not_to be_enabled
  end

  describe '.active_at_meta?' do
    let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
    let(:settings_url) { "https://graph.facebook.com/v23.0/#{channel.provider_config['phone_number_id']}/settings" }

    it 'is false when Meta answers with an error' do
      stub = stub_request(:get, settings_url).to_return(status: 500, body: '')
      expect(described_class.active_at_meta?(channel)).to be(false)
      expect(stub).to have_been_requested.once
    end

    it 'does not call Meta without token' do
      channel.provider_config = channel.provider_config.except('api_key')
      expect(described_class.active_at_meta?(channel)).to be(false)
      expect(a_request(:any, /graph.facebook.com/)).not_to have_been_made
    end
  end
end
