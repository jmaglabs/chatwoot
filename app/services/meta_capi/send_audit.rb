# Writes each Conversions API attempt to the Super Admin webhook audit
# (outbound_webhook_deliveries, kind meta_capi): what went to Meta and what
# Meta answered. All attempts of one event share a row. The token goes only in
# the Authorization header, which is never recorded here; the audit itself
# filters secrets and drops rows after 30 days.
class MetaCapi::SendAudit
  def initialize(event:, dataset_id:)
    @event = event
    @dataset_id = dataset_id
  end

  def record(payload, test_code, result, started_at)
    body = { data: [payload] }
    body[:test_event_code] = test_code if test_code.present?
    audit.attempt(state_for(result), started_at: started_at, http_status: result.status, exchange: {
                    request: { headers: { 'Content-Type' => 'application/json' }, body: body.to_json },
                    response: response_for(result)
                  })
  end

  private

  def audit
    OutboundWebhooks::Audit.new(kind: :meta_capi, url: "#{MetaCapi::Client::BASE_URL}/#{@dataset_id}/events",
                                payload: { event: @event.meta_event, account_id: @event.account_id },
                                delivery_id: "meta-capi-#{@event.id}", account_id: @event.account_id)
  end

  def state_for(result)
    return :delivered if result.ok

    result.retryable? ? :retrying : :failed
  end

  def response_for(result)
    return if result.network_error?

    { status: result.status, headers: { 'Content-Type' => 'application/json' }, body: result.body.to_json,
      content_type: 'application/json' }
  end
end
