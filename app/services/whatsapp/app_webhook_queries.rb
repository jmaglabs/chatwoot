# Read-only Meta queries about the app behind a WhatsApp Cloud token (JMAG Labs fork), used by
# Whatsapp::WebhookCheckService (Conexão e segurança › Verificar webhook).
module Whatsapp::AppWebhookQueries
  # The Meta app the access token belongs to ({ id, name }).
  def fetch_token_app
    response = HTTParty.get("#{Whatsapp::FacebookApiClient::BASE_URI}/#{@api_version}/app", headers: request_headers)

    handle_response(response, 'Token app fetch failed')
  end

  # The app-level webhook of a Meta app (callback URL and fields per object). Needs the app token (app id + app secret),
  # so a refusal here usually means the app secret does not belong to the app.
  def fetch_app_subscriptions(app_id, app_secret)
    response = HTTParty.get(
      "#{Whatsapp::FacebookApiClient::BASE_URI}/#{@api_version}/#{app_id}/subscriptions",
      query: { access_token: "#{app_id}|#{app_secret}" }
    )

    handle_response(response, 'App webhook subscriptions fetch failed')
  end

  # The app itself ({ id, name }) read with the app token (app id + app secret). Meta answers only when the secret
  # belongs to that app, so this confirms the pair before it is saved in the inbox.
  def fetch_app_with_secret(app_id, app_secret)
    response = HTTParty.get(
      "#{Whatsapp::FacebookApiClient::BASE_URI}/#{@api_version}/#{app_id}",
      query: { fields: 'id,name', access_token: "#{app_id}|#{app_secret}" }
    )

    handle_response(response, 'App fetch with app token failed')
  end
end
