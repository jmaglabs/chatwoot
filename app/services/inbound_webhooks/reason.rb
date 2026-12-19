# Why a received webhook was refused or left without a job, as a code for the Super Admin audit (JMAG Labs fork).
# The endpoint notes the code in the Rack env and InboundWebhooks::RequestAudit saves it in error_type, so the
# endpoint does not depend on the audit. The sentences are in config/locales/webhook_audit_reasons.*.yml.
module InboundWebhooks::Reason
  ENV_KEY = 'chatwoot.inbound_webhook_reason'.freeze

  # Answered with 200 and not processed on purpose.
  IGNORED = %w[repeated_from_other_app unknown_number not_cloud_inbox inactive_number inactive_account
               app_secret_missing reauthorization_required unused_event].freeze
  REJECTED = %w[invalid_app_signature facebook_app_secret_missing facebook_refused unauthorized old_url].freeze
  ALL = (IGNORED + REJECTED).freeze

  # For webhooks audited before the endpoints noted a reason, and for endpoints that do not note one.
  INFERRED = {
    ['whatsapp', 401] => 'invalid_app_signature',
    ['whatsapp', 410] => 'old_url',
    ['instagram', 401] => 'invalid_app_signature',
    ['facebook', 400] => 'facebook_refused'
  }.freeze

  class << self
    def note(env, code)
      env[ENV_KEY] = code
    end

    def infer(provider, http_status)
      INFERRED[[provider, http_status]] || ('unauthorized' if [401, 403].include?(http_status))
    end
  end
end
