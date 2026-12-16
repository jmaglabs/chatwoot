class SuperAdmin::WebhookAuditsController < SuperAdmin::ApplicationController
  DIRECTIONS = %w[inbound outbound].freeze

  def index
    @direction = params[:direction].presence_in(DIRECTIONS) || 'inbound'
    @direction == 'outbound' ? load_outbound : load_inbound
  end

  private

  def load_inbound
    scope = InboundWebhookDelivery.where(created_at: Internal::PruneInboundWebhookDeliveriesJob::RETENTION.ago..).order(id: :desc)
    @providers = InboundWebhooks::RequestAudit::PROVIDERS
    @provider = params[:provider].presence_in(@providers)
    scope = scope.where(provider: @provider) if @provider
    @deliveries = scope.includes(:inbound_webhook_jobs).page(params[:page]).per(50)
  end

  def load_outbound
    scope = OutboundWebhookDelivery.where(created_at: Internal::PruneOutboundWebhookDeliveriesJob::RETENTION.ago..).order(id: :desc)
    @kinds = OutboundWebhooks::Audit::KINDS
    @kind = params[:kind].presence_in(@kinds)
    @states = OutboundWebhookDelivery.states.keys
    @state = params[:state].presence_in(@states)
    scope = scope.where(kind: @kind) if @kind
    scope = scope.where(state: @state) if @state
    @deliveries = scope.page(params[:page]).per(50)
  end
end
