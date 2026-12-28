class Integrations::Facebook::WebhookServer < Facebook::Messenger::Server
  MISSING_SECRET_LOG_KEY = 'FACEBOOK_WEBHOOK_MISSING_SECRET_LOGGED'.freeze
  MISSING_SECRET_LOG_INTERVAL = 1.hour

  private

  def check_integrity
    if app_secret_for(parsed_body.dig('entry', 0, 'id')).blank?
      log_missing_secret
      InboundWebhooks::Reason.note(@request.env, 'facebook_app_secret_missing')
      raise Facebook::Messenger::BadRequestError, 'Error checking message integrity'
    end

    super
  end

  # The gem only knows messages; what happens in the posts of the page comes in `changes`.
  def trigger(events)
    Array(events['entry']).each do |entry|
      next unless Array(entry['changes']).any? { |change| change['field'] == 'feed' && change.dig('value', 'item') == 'comment' }

      Webhooks::FacebookFeedJob.perform_later(entry)
    end
    super
  end

  # Meta sends every event again and again while the secret is missing. Each rejection is in the
  # webhook audit; the log gets one line an hour for the whole installation.
  def log_missing_secret
    return unless Redis::Alfred.set(MISSING_SECRET_LOG_KEY, 1, nx: true, ex: MISSING_SECRET_LOG_INTERVAL.to_i)

    Rails.logger.error('Rejected Facebook webhook: FB_APP_SECRET is not configured')
  end

  def app_secret_for(facebook_page_id)
    @app_secrets ||= {}
    return @app_secrets[facebook_page_id] if @app_secrets.key?(facebook_page_id)

    @app_secrets[facebook_page_id] = super
  end
end
