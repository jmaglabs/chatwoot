class SuperAdmin::WebhookAuditsController < SuperAdmin::ApplicationController
  def index
    scope = InboundWebhookDelivery.where(created_at: Internal::PruneInboundWebhookDeliveriesJob::RETENTION.ago..).order(id: :desc)
    @providers = InboundWebhooks::RequestAudit::PROVIDERS
    @provider = params[:provider].presence_in(@providers)
    scope = scope.where(provider: @provider) if @provider
    @deliveries = scope.includes(:inbound_webhook_jobs).page(params[:page]).per(50)
  end
end
