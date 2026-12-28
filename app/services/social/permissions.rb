# What the login of an inbox lets us do there. Meta only tells through debug_token, asked in the name of the app.
# https://developers.facebook.com/docs/graph-api/reference/debug_token
class Social::Permissions
  REQUIRED = {
    publish: { 'instagram' => %w[instagram_basic instagram_content_publish], 'facebook' => %w[pages_manage_posts pages_read_engagement] },
    comment: { 'instagram' => %w[instagram_manage_comments], 'facebook' => %w[pages_read_user_content pages_manage_engagement] }
  }.freeze
  CACHE_FOR = 10.minutes
  TIMEOUT = 8

  pattr_initialize :inbox

  # nil when Meta did not say: then sending tells.
  def granted?(use = :publish)
    key = ['social-permissions', channel.class.name, channel.id, channel.updated_at.to_f]
    scopes = Rails.cache.fetch(key, expires_in: CACHE_FOR, skip_nil: true) { read_scopes }
    (REQUIRED.fetch(use).fetch(SocialPresenter.network(inbox)) - scopes).empty? if scopes
  end

  private

  delegate :channel, to: :inbox

  def read_scopes
    return if app.any?(&:blank?)

    data = HTTParty.get("#{channel.base_uri}/debug_token", query: { input_token: channel.access_token }, timeout: TIMEOUT,
                                                           headers: { 'Authorization' => "Bearer #{app.join('|')}" }).parsed_response
    data.dig('data', 'scopes') if data.is_a?(Hash)
  rescue *Instagram::GraphClient::NETWORK_ERRORS => e
    Rails.logger.warn("[Social] permissions not read: #{e.class}")
    nil
  end

  def app
    @app ||= if channel.is_a?(Channel::FacebookPage)
               [GlobalConfigService.load('FB_APP_ID', ''), GlobalConfigService.load('FB_APP_SECRET', '')]
             else
               [GlobalConfigService.load('INSTAGRAM_UNIFIED_APP_ID', nil), GlobalConfigService.load('INSTAGRAM_UNIFIED_APP_SECRET', nil)]
             end
  end
end
