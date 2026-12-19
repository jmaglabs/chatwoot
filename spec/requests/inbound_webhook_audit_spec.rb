require 'rails_helper'

RSpec.describe 'Inbound webhook audit', type: :request do
  let(:audit_path) { '/super_admin/webhook_audits' }

  it 'records a real inbound request, its queued job and its execution with the bot token filtered' do
    post '/webhooks/telegram/fixture-path', params: { fixture: 'fixture-content' }, as: :json

    expect(response).to have_http_status(:ok)
    delivery = InboundWebhookDelivery.last
    expect(delivery).to have_attributes(provider: 'telegram', http_status: 200, audit_status: :queued)
    job = enqueued_jobs.find { |entry| entry[:job] == Webhooks::TelegramEventsJob }
    ActiveJob::Base.execute(job.stringify_keys)

    expect(delivery.reload.audit_status).to eq(:ignored)
    expect(delivery.request_data['url']).to end_with('/webhooks/telegram/[FILTRADO]')
    expect(delivery.request_data.dig('body', 'text')).to include('fixture-content')
    expect(delivery.attributes.to_s).not_to include('fixture-path')
  end

  it 'records a failed job and updates the same audit after a subsequent successful attempt' do
    stub_const('WebhookAuditSpecProcessor', Class.new do
      def self.process; end
    end)
    processor = class_double(WebhookAuditSpecProcessor).as_stubbed_const
    job_class = Class.new(ApplicationJob) do
      def perform
        WebhookAuditSpecProcessor.process
      end
    end
    stub_const('WebhookAuditSpecJob', job_class)
    allow(processor).to receive(:process).and_raise(ArgumentError, 'fixture-unrecorded-error')
    rack_app = lambda do |_env|
      job_class.perform_later
      [202, {}, []]
    end
    InboundWebhooks::RequestAudit.new(rack_app).call(Rack::MockRequest.env_for('/webhooks/twitter', method: 'POST'))
    delivery = InboundWebhookDelivery.last
    serialized_job = enqueued_jobs.last.stringify_keys

    expect { ActiveJob::Base.execute(serialized_job) }.to raise_error(ArgumentError)
    expect(delivery.reload).to have_attributes(audit_status: :failed, audit_error_type: 'ArgumentError')
    expect(delivery.inbound_webhook_jobs.first.attributes.to_s).not_to include('fixture-unrecorded-error')

    allow(processor).to receive(:process).and_return(nil)
    ActiveJob::Base.execute(serialized_job)
    expect(delivery.reload).to have_attributes(audit_status: :processed, audit_error_type: nil)
    expect(delivery.inbound_webhook_jobs.size).to eq(1)
  end

  it 'records a rejected or unavailable endpoint separately from a completed job' do
    with_modified_env(STRIPE_APP_WEBHOOK_SECRET: nil) do
      post '/webhooks/stripe_app', params: { ignored: 'fixture-content' }, as: :json
    end

    expect(response).to have_http_status(:service_unavailable)
    expect(InboundWebhookDelivery.last).to have_attributes(provider: 'stripe_app', http_status: 503, audit_status: :failed)
  end

  it 'restricts the audit view to Super Admin and renders results in the installation language' do
    delivery = InboundWebhookDelivery.create!(provider: 'telegram', http_status: 200)
    delivery.inbound_webhook_jobs.create!(job_id: SecureRandom.uuid, state: :processed)
    sign_in(create(:user))

    get audit_path
    expect(response).to have_http_status(:redirect)

    sign_in(create(:super_admin), scope: :super_admin)
    with_modified_env(DEFAULT_LOCALE: 'pt_BR') { get audit_path }
    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Auditoria de webhooks', 'Processado')
  end

  describe 'reason of a refused or ignored webhook' do
    def open_audit(path)
      sign_in(create(:super_admin), scope: :super_admin)
      with_modified_env(DEFAULT_LOCALE: 'pt_BR') { get path }
      expect(response).to have_http_status(:ok)
      CGI.unescapeHTML(response.body)
    end

    it 'shows a sentence for a number without an inbox, in the list and on the page of the webhook', :aggregate_failures do
      change = { field: 'messages', value: { metadata: { phone_number_id: '9999', display_phone_number: '5500000000000' } } }
      post '/webhooks/whatsapp', params: { object: 'whatsapp_business_account', entry: [{ id: 'waba-x', changes: [change] }] }, as: :json
      delivery = InboundWebhookDelivery.last
      expect(delivery).to have_attributes(http_status: 200, audit_status: :ignored, audit_reason: 'unknown_number')

      expect(open_audit(audit_path)).to include('Número sem caixa no Chatwoot', 'Ignorado')
      expect(open_audit("#{audit_path}/#{delivery.id}")).to include('Motivo', 'Número sem caixa no Chatwoot')
    end

    it 'tells that the Facebook app secret is missing, with one line an hour in the log', :aggregate_failures do
      InstallationConfig.where(name: 'FB_APP_SECRET').delete_all
      GlobalConfig.clear_cache
      Redis::Alfred.delete(Integrations::Facebook::WebhookServer::MISSING_SECRET_LOG_KEY)
      allow(Rails.logger).to receive(:error).and_call_original
      2.times { post '/bot', params: { object: 'instagram', entry: [{ id: '1', messaging: [] }] }, as: :json }

      expect(Rails.logger).to have_received(:error).with(/FB_APP_SECRET is not configured/).once

      expect(response).to have_http_status(:bad_request)
      expect(InboundWebhookDelivery.last).to have_attributes(audit_status: :rejected, audit_reason: 'facebook_app_secret_missing')
      expect(open_audit(audit_path)).to include('Instagram/Facebook: segredo do app não configurado')
    end

    it 'explains the webhooks recorded before the reason was saved' do
      InboundWebhookDelivery.create!(provider: 'whatsapp', http_status: 401)
      InboundWebhookDelivery.create!(provider: 'facebook', http_status: 400)

      expect(open_audit(audit_path)).to include('Assinatura não confere: o aviso veio de outro app da Meta',
                                                'a assinatura não confere ou o segredo do app não está configurado')
    end

    it 'keeps the class of an error and shows nothing for an accepted webhook', :aggregate_failures do
      expect(InboundWebhookDelivery.new(provider: 'whatsapp', http_status: 500, error_type: 'ArgumentError').audit_reason).to be_nil
      expect(InboundWebhookDelivery.new(provider: 'whatsapp', http_status: 200).audit_reason).to be_nil
    end

    it 'has a sentence for every reason in English and Portuguese' do
      %i[en pt_BR].product(InboundWebhooks::Reason::ALL).each do |locale, code|
        expect(I18n.exists?("super_admin.webhook_audits.reasons.#{code}", locale, fallback: false)).to be(true), "#{locale} #{code}"
      end
    end
  end

  it 'rejects page numbers outside PostgreSQL offset bounds' do
    sign_in(create(:super_admin), scope: :super_admin)

    get audit_path, params: { page: '10000000000000000000' }

    expect(response).to have_http_status(:unprocessable_content)
  end
end
