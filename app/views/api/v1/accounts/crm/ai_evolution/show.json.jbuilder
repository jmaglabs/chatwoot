period = @summary[:period]
json.period do
  json.days period[:days]
  json.from period[:from].iso8601
  json.to period[:to].iso8601
end
json.agents @summary[:agents] do |agent|
  json.id agent[:id]
  json.name agent[:name]
  json.current agent[:current]
  json.previous agent[:previous]
end
json.failures @summary[:failures] do |failure|
  json.merge! failure.except(:created_at)
  json.created_at failure[:created_at].iso8601
end
json.errors_by_code @summary[:errors_by_code]
