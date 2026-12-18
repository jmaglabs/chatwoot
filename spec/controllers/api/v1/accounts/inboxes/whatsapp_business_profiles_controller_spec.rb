require 'rails_helper'

RSpec.describe 'WhatsApp business profile of an inbox API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end
  let(:inbox) { channel.inbox }
  let(:result) { { saved: ['about'], failed: [], business_profile: { 'about' => 'New about' } } }
  let(:service) { instance_double(Whatsapp::BusinessProfiles::UpdateService, perform: result) }

  before do
    allow(Whatsapp::WebhookSetupService).to receive(:new).and_return(instance_double(Whatsapp::WebhookSetupService, perform: true))
    allow(Whatsapp::BusinessProfiles::UpdateService).to receive(:new).and_return(service)
  end

  def update_profile(params, user: admin, inbox_id: inbox.id)
    patch "/api/v1/accounts/#{account.id}/inboxes/#{inbox_id}/whatsapp_business_profile",
          params: params, headers: user&.create_new_auth_token
  end

  it 'saves only the fields received and returns what was saved, without the token' do
    update_profile({ about: 'New about', websites: [''], api_key: 'x' })

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq(result.deep_stringify_keys)
    expect(Whatsapp::BusinessProfiles::UpdateService).to have_received(:new)
      .with(channel, { 'about' => 'New about', 'websites' => [''] }, picture: nil)
  end

  it 'receives the picture as a file' do
    update_profile({ picture: Rack::Test::UploadedFile.new(Rails.root.join('spec/assets/avatar.png'), 'image/png') })

    expect(response).to have_http_status(:ok)
    expect(Whatsapp::BusinessProfiles::UpdateService).to have_received(:new)
      .with(channel, {}, picture: an_instance_of(ActionDispatch::Http::UploadedFile))
  end

  it 'does nothing without a change' do
    update_profile({ name: 'x' })

    expect(response).to have_http_status(:unprocessable_entity)
    expect(Whatsapp::BusinessProfiles::UpdateService).not_to have_received(:new)
  end

  it 'refuses agents, visitors and inboxes of other accounts' do
    update_profile({ about: 'x' }, user: agent)
    expect(response).to have_http_status(:unauthorized)

    update_profile({ about: 'x' }, user: nil)
    expect(response).to have_http_status(:unauthorized)

    update_profile({ about: 'x' }, inbox_id: create(:inbox).id)
    expect(response).to have_http_status(:not_found)
    expect(Whatsapp::BusinessProfiles::UpdateService).not_to have_received(:new)
  end

  it 'refuses inboxes that are not WhatsApp Cloud API' do
    update_profile({ about: 'x' }, inbox_id: create(:inbox, account: account).id)

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['error']).to eq(I18n.t('whatsapp_business_profile.errors.not_cloud_inbox'))
  end
end
