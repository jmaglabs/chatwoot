class SuperAdmin::WebhookAuditsController < SuperAdmin::ApplicationController
  DIRECTIONS = %w[inbound outbound].freeze
  HTTP_RANGES = { '2xx' => 200..299, '3xx' => 300..399, '4xx' => 400..499, '5xx' => 500..599, 'none' => nil }.freeze
  CONTENT_COLUMNS = %w[request_data response_data attempts_data].freeze

  def index
    @direction = direction
    @http_ranges = HTTP_RANGES.keys
    @http = params[:http].presence_in(@http_ranges)
    @direction == 'outbound' ? load_outbound : load_inbound
  end

  def show
    @direction = direction
    @delivery = model.where(created_at: retention.ago..).find(params[:id])
  end

  private

  def direction
    params[:direction].presence_in(DIRECTIONS) || 'inbound'
  end

  def model
    @direction == 'outbound' ? OutboundWebhookDelivery : InboundWebhookDelivery
  end

  def retention
    (@direction == 'outbound' ? Internal::PruneOutboundWebhookDeliveriesJob : Internal::PruneInboundWebhookDeliveriesJob)::RETENTION
  end

  # The list leaves the raw content out; it is read only on the detail page.
  def listing
    model.select(model.column_names - CONTENT_COLUMNS).where(created_at: retention.ago..).order(id: :desc)
  end

  def by_http(scope)
    return scope unless @http

    scope.where(http_status: HTTP_RANGES[@http])
  end

  def load_inbound
    scope = listing
    @providers = InboundWebhooks::RequestAudit::PROVIDERS
    @provider = params[:provider].presence_in(@providers)
    scope = scope.where(provider: @provider) if @provider
    @deliveries = by_http(scope).includes(:inbound_webhook_jobs).page(params[:page]).per(50)
  end

  def load_outbound
    scope = listing
    @kinds = OutboundWebhooks::Audit::KINDS
    @kind = params[:kind].presence_in(@kinds)
    @states = OutboundWebhookDelivery.states.keys
    @state = params[:state].presence_in(@states)
    scope = scope.where(kind: @kind) if @kind
    scope = scope.where(state: @state) if @state
    @deliveries = by_http(scope).page(params[:page]).per(50)
  end
end
