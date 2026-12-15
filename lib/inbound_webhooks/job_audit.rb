module InboundWebhooks::JobAudit
  def serialize
    return super unless @inbound_webhook_delivery_id

    super.merge('inbound_webhook_delivery_id' => @inbound_webhook_delivery_id)
  end

  def deserialize(job_data)
    super
    @inbound_webhook_delivery_id = job_data['inbound_webhook_delivery_id']
  end

  def enqueue(...)
    @inbound_webhook_delivery_id ||= ActiveSupport::IsolatedExecutionState[:inbound_webhook_delivery_id]
    return super unless @inbound_webhook_delivery_id

    InboundWebhooks::Audit.track_job(@inbound_webhook_delivery_id, self)
    result = super
    @inbound_webhook_retry_queued = result if @inbound_webhook_running
    InboundWebhooks::Audit.job_state(self, :failed, enqueue_error) unless result
    result
  rescue StandardError => e
    InboundWebhooks::Audit.job_state(self, :failed, e) if @inbound_webhook_delivery_id
    raise
  end

  def perform_now
    return super unless @inbound_webhook_delivery_id

    @inbound_webhook_running = true
    @inbound_webhook_retry_queued = false
    @inbound_webhook_ignored = false
    InboundWebhooks::Audit.job_state(self, :processing)
    result = super
    record_performance(result)
    result
  rescue StandardError => e
    InboundWebhooks::Audit.job_state(self, :failed, e) if @inbound_webhook_delivery_id
    raise
  ensure
    @inbound_webhook_running = false
  end

  private

  def ignore_inbound_webhook
    @inbound_webhook_ignored = true
    nil
  end

  def record_performance(result)
    if @inbound_webhook_retry_queued
      InboundWebhooks::Audit.job_state(self, :queued, result)
    elsif result.is_a?(Exception)
      InboundWebhooks::Audit.job_state(self, :failed, result)
    else
      InboundWebhooks::Audit.job_state(self, @inbound_webhook_ignored ? :ignored : :processed)
    end
  end
end
