require 'rails_helper'

RSpec.describe 'WhatsApp secrets of an inbox API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:global_token) { 'fake-global-verify-token-0001' }
  let(:config) do
    { 'api_key' => 'fake-access-token-9876', 'app_secret' => 'fake-app-secret-5555', 'phone_number_id' => 'fake-phone-id',
      'business_account_id' => 'fake-waba-id', 'webhook_verify_token' => 'fake-old-inbox-token' }
  end
  let(:channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end
  let(:inbox) { channel.inbox }

  before do
    allow(Whatsapp::WebhookSetupService).to receive(:new).and_return(instance_double(Whatsapp::WebhookSetupService, perform: true))
    channel.update_column(:provider_config, config) # rubocop:disable Rails/SkipsModelValidations
    InstallationConfig.where(name: 'WHATSAPP_WEBHOOK_VERIFY_TOKEN').delete_all
    create(:installation_config, name: 'WHATSAPP_WEBHOOK_VERIFY_TOKEN', value: global_token, locked: false)
    GlobalConfig.clear_cache
  end

  after do
    InstallationConfig.where(name: 'WHATSAPP_WEBHOOK_VERIFY_TOKEN').delete_all
    GlobalConfig.clear_cache
  end

  def reveal(field, user: admin, inbox_id: inbox.id)
    get "/api/v1/accounts/#{account.id}/inboxes/#{inbox_id}/whatsapp_secret",
        params: { field: field }, headers: user.create_new_auth_token, as: :json
  end

  def reveal_audits
    Audited::Audit.where(auditable: inbox, action: 'secret_revealed')
  end

  describe 'as an account administrator' do
    {
      'webhook_verify_token' => 'fake-global-verify-token-0001',
      'api_key' => 'fake-access-token-9876',
      'app_secret' => 'fake-app-secret-5555'
    }.each do |field, value|
      it "returns the #{field}, uncached, and audits only who revealed which field" do
        reveal(field)

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body).to eq('field' => field, 'value' => value)
        expect(response.headers['Cache-Control']).to include('no-store')
        audit = reveal_audits.last
        expect(audit).to have_attributes(user: admin, associated_id: account.id, audited_changes: { 'field' => field })
        expect(audit.attributes.to_json).not_to include(value)
      end
    end

    it 'gives the Super Admin token, not the old token of the inbox' do
      reveal('webhook_verify_token')

      expect(response.body).not_to include('fake-old-inbox-token')
    end

    it 'never writes the value in the log' do
      logged = StringIO.new
      logger = ActiveSupport::Logger.new(logged)
      allow(Rails).to receive(:logger).and_return(logger)

      reveal('app_secret')

      expect(response).to have_http_status(:ok)
      expect(logged.string).not_to include('fake-app-secret-5555')
    end

    it 'returns 404 for a field that is not a WhatsApp secret' do
      reveal('phone_number_id')

      expect(response).to have_http_status(:not_found)
      expect(reveal_audits).to be_empty
    end

    it 'returns 404 when Super Admin has no verify token' do
      InstallationConfig.where(name: 'WHATSAPP_WEBHOOK_VERIFY_TOKEN').delete_all
      GlobalConfig.clear_cache

      reveal('webhook_verify_token')

      expect(response).to have_http_status(:not_found)
    end

    it 'does not return the access token of an Embedded Signup inbox' do
      channel.update_column(:provider_config, config.merge('source' => 'embedded_signup')) # rubocop:disable Rails/SkipsModelValidations

      reveal('api_key')

      expect(response).to have_http_status(:not_found)
      expect(response.body).not_to include('fake-access-token-9876')
    end

    it 'returns 404 for an inbox that is not WhatsApp' do
      api_inbox = create(:channel_api, account: account).inbox

      reveal('api_key', inbox_id: api_inbox.id)

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'as an agent' do
    before { create(:inbox_member, inbox: inbox, user: agent) }

    %w[webhook_verify_token api_key app_secret].each do |field|
      it "returns 403 for the #{field} and records nothing" do
        reveal(field, user: agent)

        expect(response).to have_http_status(:forbidden)
        expect(response.body).not_to include('fake-')
        expect(reveal_audits).to be_empty
      end
    end
  end

  it 'returns 401 without a session' do
    get "/api/v1/accounts/#{account.id}/inboxes/#{inbox.id}/whatsapp_secret", params: { field: 'api_key' }, as: :json

    expect(response).to have_http_status(:unauthorized)
  end
end
