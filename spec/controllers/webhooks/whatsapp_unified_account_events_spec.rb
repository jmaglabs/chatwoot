require 'rails_helper'

RSpec.describe 'Webhooks::WhatsappUnifiedController account events', type: :request do
  let(:secret) { 'app-secret-account-a' }
  let!(:channel_a) { cloud_channel('+5521900000001', '1001', app_secret: secret) }
  let!(:channel_b) { cloud_channel('+5511900000002', '2002', app_secret: secret) }
  let(:value) { { event: 'DISABLED_UPDATE', ban_info: { waba_ban_state: 'DISABLE' } } }

  def cloud_channel(phone_number, phone_number_id, waba: 'waba-1', **config)
    channel = create(:channel_whatsapp, provider: 'whatsapp_cloud', phone_number: phone_number, sync_templates: false,
                                        validate_provider_config: false)
    config = channel.provider_config.merge('phone_number_id' => phone_number_id, 'business_account_id' => waba).merge(config.stringify_keys)
    channel.update_column(:provider_config, config) # rubocop:disable Rails/SkipsModelValidations
    channel.reload
  end

  def post_event(field, value, entry_id: 'waba-1', with: secret)
    body = { object: 'whatsapp_business_account', entry: [{ id: entry_id, time: 1_790_000_000, changes: [{ field: field, value: value }] }] }.to_json
    headers = { 'CONTENT_TYPE' => 'application/json' }
    headers['X-Hub-Signature-256'] = "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', with, body)}" if with
    post '/webhooks/whatsapp', params: body, headers: headers
  end

  def expect_sent_to(*channels)
    expect(response).to have_http_status(:ok)
    expect(Webhooks::WhatsappAccountEventsJob).to have_received(:perform_later).exactly(channels.size).times
    channels.each { |channel| expect(Webhooks::WhatsappAccountEventsJob).to have_received(:perform_later).with(channel.id, anything) }
    expect(Webhooks::WhatsappEventsJob).not_to have_received(:perform_later)
  end

  before do
    InstallationConfig.where(name: 'WHATSAPP_APP_SECRET').delete_all
    GlobalConfig.clear_cache
    allow(Webhooks::WhatsappEventsJob).to receive(:perform_later)
    allow(Webhooks::WhatsappAccountEventsJob).to receive(:perform_later)
  end

  it 'reaches every inbox of the WhatsApp account, and none of another one' do
    cloud_channel('+5511900000003', '3003', waba: 'waba-2', app_secret: secret)
    post_event('account_update', value)

    expect_sent_to(channel_a, channel_b)
  end

  it 'finds the account its messages arrive through' do
    alias_channel = cloud_channel('+5511900000004', '4004', waba: 'old', webhook_messaging_account_id: 'waba-3', app_secret: secret)
    post_event('message_template_status_update', { event: 'PAUSED' }, entry_id: 'waba-3')

    expect_sent_to(alias_channel)
  end

  it 'reaches only the named number' do
    post_event('phone_number_quality_update', { display_phone_number: '55 11 90000-0002', current_limit: 'TIER_2K' })
    expect_sent_to(channel_b)
  end

  it 'reaches only the number of a phone alert' do
    post_event('account_alerts', { entity_type: 'PHONE_NUMBER', entity_id: '1001', alert_info: {} })
    expect_sent_to(channel_a)
  end

  it 'uses waba_info when account_update comes through another business' do
    post_event('account_update', { event: 'PARTNER_REMOVED', waba_info: { waba_id: 'waba-1' } }, entry_id: 'partner-business')
    expect_sent_to(channel_a, channel_b)
  end

  it 'ignores an unknown WhatsApp account with 200' do
    post_event('account_update', value.merge(waba_info: { waba_id: 'someone-else' }))
    expect_sent_to
  end

  it 'checks the signature of each inbox' do
    other = cloud_channel('+5511900000005', '5005', app_secret: 'another-app-secret')
    post_event('account_update', value, with: 'another-app-secret')

    expect_sent_to(other)
  end

  it 'refuses a wrong signature' do
    post_event('account_update', value, with: 'wrong')

    expect(response).to have_http_status(:unauthorized)
    expect(Webhooks::WhatsappAccountEventsJob).not_to have_received(:perform_later)
  end

  it 'never accepts an account event without a signature, even when the inbox has no app secret' do
    cloud_channel('+5511900000006', '6006', waba: 'waba-6', source: 'manual', app_secret: nil)
    post_event('account_update', value, entry_id: 'waba-6', with: nil)

    expect_sent_to
  end

  it 'still warns an inbox that lost the connection' do
    channel_b.update_column(:provider_config, channel_b.provider_config.merge('source' => 'embedded_signup')) # rubocop:disable Rails/SkipsModelValidations
    channel_b.prompt_reauthorization!
    post_event('account_update', value)

    expect_sent_to(channel_a, channel_b)
  end

  it 'sends the marketing choice only to the number the customer chose' do
    metadata = { display_phone_number: '5521900000001', phone_number_id: '1001' }
    post_event('user_preferences', { metadata: metadata, user_preferences: [] })

    expect_sent_to(channel_a)
  end
end
