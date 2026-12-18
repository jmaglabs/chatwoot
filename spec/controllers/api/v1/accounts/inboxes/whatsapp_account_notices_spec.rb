require 'rails_helper'

RSpec.describe 'Inbox WhatsApp account notices API', type: :request do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:channel) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:inbox) { channel.inbox }
  let(:url) { "/api/v1/accounts/#{account.id}/inboxes/#{inbox.id}/whatsapp_account_notices" }

  before do
    config = channel.provider_config.merge('business_account_id' => 'waba-1', 'phone_number_id' => '1001')
    channel.update_column(:provider_config, config) # rubocop:disable Rails/SkipsModelValidations
  end

  it 'shows the active notices of this account and number, newest first', :aggregate_failures do
    create(:whatsapp_account_notice, account: account, occurred_at: 2.days.ago)
    create(:whatsapp_account_notice, account: account, subject: 'alert:x', kind: 'account_alert', data: { alert: 'Texto' }, phone_number_id: '1001')
    create(:whatsapp_account_notice, account: account, subject: 'alert:x', kind: 'account_alert', data: { alert: 'Outro' }, phone_number_id: '2002')
    create(:whatsapp_account_notice, account: account, subject: 'old', occurred_at: 40.days.ago)
    create(:whatsapp_account_notice, account: account, subject: 'closed', active: false)
    create(:whatsapp_account_notice, account: account, subject: 'other-waba', business_account_id: 'waba-2')
    create(:whatsapp_account_notice, subject: 'other-account')

    get url, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['payload'].pluck('title')).to eq(
      ['A Meta enviou um alerta sobre sua conta do WhatsApp', 'A Meta bloqueou sua conta do WhatsApp']
    )
    expect(response.parsed_body['payload'].first).to include('body' => 'Mensagem da Meta: Texto', 'occurred_at' => be_present)
  end

  it 'is only for administrators of the account', :aggregate_failures do
    create(:inbox_member, inbox: inbox, user: agent)
    get url, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)

    get url, headers: create(:user, :administrator, account: create(:account)).create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
  end

  it 'is empty for other channels' do
    web = create(:inbox, account: account)
    get "/api/v1/accounts/#{account.id}/inboxes/#{web.id}/whatsapp_account_notices", headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body).to eq('payload' => [])
  end
end
