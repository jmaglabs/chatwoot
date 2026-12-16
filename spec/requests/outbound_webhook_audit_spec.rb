require 'rails_helper'

RSpec.describe 'Outbound webhook audit', type: :request do
  let(:audit_path) { '/super_admin/webhook_audits' }
  let(:answer) { SafeFetch::Result.new(tempfile: nil, filename: nil, content_type: nil, status: 200) }

  def audit(delivery_id, kind: 'account_webhook', state: :delivered, **attributes)
    OutboundWebhookDelivery.create!(delivery_id: delivery_id, kind: kind, state: state, **attributes)
  end

  it 'shows a webhook sent by Chatwoot to Super Admin only, in the installation language' do
    allow(SafeFetch).to receive(:fetch).and_yield(answer)
    WebhookJob.perform_now('https://hooks.example.com/fixture-path?token=fixture-token',
                           { event: 'message_created', account: { id: 7 }, content: 'fixture-content' },
                           :account_webhook, delivery_id: 'fixture-delivery')
    sign_in(create(:user))

    get audit_path, params: { direction: 'outbound' }
    expect(response).to have_http_status(:redirect)

    sign_in(create(:super_admin), scope: :super_admin)
    with_modified_env(DEFAULT_LOCALE: 'pt_BR') { get audit_path, params: { direction: 'outbound' } }
    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Webhooks enviados pelo Chatwoot', 'Webhook da conta', 'message_created',
                                     'hooks.example.com', 'Entregue', 'fixture-delivery')
    expect(response.body).not_to include('fixture-path', 'fixture-token', 'fixture-content')
  end

  it 'filters the sent webhooks by type and result' do
    audit('failed-bot-delivery', kind: 'agent_bot_webhook', state: :failed, http_status: 500)
    audit('delivered-bot-delivery', kind: 'agent_bot_webhook')
    audit('failed-account-delivery', state: :failed)
    sign_in(create(:super_admin), scope: :super_admin)

    get audit_path, params: { direction: 'outbound', kind: 'agent_bot_webhook', state: 'failed' }

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('failed-bot-delivery')
    expect(response.body).not_to include('delivered-bot-delivery', 'failed-account-delivery')
  end

  it 'keeps the received webhooks as the default tab and ignores unknown filters' do
    audit('hidden-sent-delivery')
    sign_in(create(:super_admin), scope: :super_admin)

    with_modified_env(DEFAULT_LOCALE: 'pt_BR') { get audit_path, params: { direction: 'sideways', kind: 'unknown' } }

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Webhooks recebidos nos últimos 30 dias', 'Recebidos', 'Enviados')
    expect(response.body).not_to include('hidden-sent-delivery')
  end

  it 'rejects page numbers outside PostgreSQL offset bounds on the sent tab' do
    sign_in(create(:super_admin), scope: :super_admin)

    get audit_path, params: { direction: 'outbound', page: '10000000000000000000' }

    expect(response).to have_http_status(:unprocessable_content)
  end
end
