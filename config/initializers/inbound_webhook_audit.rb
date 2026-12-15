require Rails.root.join('lib/inbound_webhooks/job_audit')

ActiveSupport.on_load(:active_job) do
  prepend InboundWebhooks::JobAudit
end
