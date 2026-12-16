json.id webhook.id
json.name webhook.name
json.url webhook.url
json.account_id webhook.account_id
json.subscriptions webhook.subscriptions
json.payload_format webhook.payload_format
# The OpenBot secret was pasted by the user and is never shown back.
if webhook.format_openbot?
  json.signing_secret_set webhook.secret.present?
else
  json.secret webhook.secret
end
if webhook.inbox_belongs_to_account?
  json.inbox do
    json.id webhook.inbox.id
    json.name webhook.inbox.name
  end
end
