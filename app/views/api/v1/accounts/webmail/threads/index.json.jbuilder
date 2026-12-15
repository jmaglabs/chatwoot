json.payload @rows do |row|
  json.partial! 'api/v1/accounts/webmail/threads/thread', row: row
end

json.meta do
  json.total @total
  json.page @page
  json.per_page Api::V1::Accounts::Webmail::BaseController::PER_PAGE
end
