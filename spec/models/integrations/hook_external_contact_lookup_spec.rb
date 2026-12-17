require 'rails_helper'

RSpec.describe Integrations::Hook do
  let(:account) { create(:account) }

  def build_hook(settings = {})
    build(:integrations_hook, :external_contact_lookup, account: account).tap do |hook|
      hook.settings = hook.settings.merge(settings)
    end
  end

  context 'without Active Record encryption keys' do
    before do
      described_class.name
      allow(Chatwoot).to receive(:encryption_configured?).and_return(false)
    end

    it 'cannot be saved, so the token is never stored as plain text' do
      hook = build_hook

      expect(hook).not_to be_valid
      expect(hook.errors.full_messages.join).to include(I18n.t('errors.external_contact_lookup.encryption_unavailable'))
    end

    it 'is listed but never enabled' do
      app = Integrations::App.find(id: 'external_contact_lookup')

      expect(app.active?(account)).to be(true)
      expect(app.enabled?(account)).to be(false)
    end
  end

  context 'with Active Record encryption keys' do
    before do
      described_class.name
      allow(Chatwoot).to receive(:encryption_configured?).and_return(true)
    end

    it 'accepts a public https endpoint and a system name' do
      expect(build_hook).to be_valid
    end

    it 'rejects http, internal and metadata endpoints' do
      {
        'http://crm.example.com/lookup' => :https_required,
        'https://localhost/lookup' => :internal_address,
        'https://10.1.2.3/lookup' => :internal_address,
        'https://169.254.169.254/latest/meta-data/' => :internal_address,
        'https://metadata.google.internal/' => :internal_address,
        'https://user:pass@crm.example.com/lookup' => :credentials_in_url,
        'https://crm.example.com:22/lookup' => :port_not_allowed
      }.each do |url, code|
        hook = build_hook('endpoint_url' => url)

        expect(hook).not_to be_valid, url
        expect(hook.errors.full_messages.join).to include(I18n.t("errors.external_contact_lookup.endpoint.#{code}")), url
      end
    end

    it 'requires a system name up to 60 characters' do
      expect(build_hook('system_name' => ' ')).not_to be_valid
      expect(build_hook('system_name' => 'C' * 61)).not_to be_valid
    end

    it 'refuses unknown settings' do
      expect(build_hook('api_password' => 'nao-guardar')).not_to be_valid
    end

    it 'generates an access token and is enabled for the account' do
      hook = build_hook
      hook.access_token = nil
      hook.save!

      expect(hook.access_token).to be_present
      expect(Integrations::App.find(id: 'external_contact_lookup').enabled?(account)).to be(true)

      hook.update!(status: 'disabled')
      expect(Integrations::App.find(id: 'external_contact_lookup').enabled?(account)).to be(false)
    end
  end

  it 'stores the access token encrypted' do
    skip('encryption keys missing; see run_mfa_spec workflow') unless Chatwoot.encryption_configured?

    hook = create(:integrations_hook, :external_contact_lookup, account: account, access_token: 'token-ficticio-123')

    expect(hook.reload.read_attribute_before_type_cast(:access_token).to_s).not_to include('token-ficticio-123')
    expect(hook.access_token).to eq('token-ficticio-123')
    expect(hook.encrypted_attribute?(:access_token)).to be(true)
  end
end
