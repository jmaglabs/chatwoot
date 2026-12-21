json.payload do
  json.array! @menus do |menu|
    json.partial! 'api/v1/accounts/twilio_voice_menus/menu', menu: menu, inboxes: @inboxes
  end
end
