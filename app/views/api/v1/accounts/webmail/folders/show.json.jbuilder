json.counts @counts

json.labels @labels do |label|
  json.id label.id
  json.title label.title
  json.color label.color
  json.description label.description
end
