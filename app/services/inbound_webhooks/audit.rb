class InboundWebhooks::Audit
  class << self
    def receive(provider, request_data = nil)
      safely { InboundWebhookDelivery.create!(provider: provider, request_data: request_data) }
    end

    # reason: a code of InboundWebhooks::Reason
    def respond(delivery, status, error = nil, response_data: nil, reason: nil)
      response_data = (response_data || { 'status' => status }).merge('error' => WebhookAudits::Content.error(error)).compact
      safely { delivery.update!(http_status: status, error_type: error&.class&.name || reason, response_data: response_data) }
    end

    def track_job(delivery_id, job)
      safely do
        InboundWebhookJob.find_or_create_by!(job_id: job.job_id) do |attempt|
          attempt.inbound_webhook_delivery_id = delivery_id
        end
      end
    end

    def job_state(job, state, error = nil)
      safely do
        attempt = InboundWebhookJob.find_by(job_id: job.job_id)
        attempt&.with_lock do
          attempt.update!(state: state, error_type: error&.class&.name) unless attempt.processed?
        end
      end
    end

    private

    def safely
      yield
    rescue ActiveRecord::ActiveRecordError => e
      Rails.logger.warn("Inbound webhook audit could not write (#{e.class.name})")
      nil
    end
  end
end
