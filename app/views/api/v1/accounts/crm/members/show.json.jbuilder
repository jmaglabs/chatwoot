json.payload @users do |user|
  json.id user.id
  json.name user.name
  json.available_name user.available_name
  json.email user.email
  json.thumbnail user.avatar_url
end
