json.payload @stages do |stage|
  json.partial! 'api/v1/accounts/crm/stages/stage', stage: stage
end
