json.payload @drafts do |draft|
  json.partial! 'api/v1/accounts/webmail/drafts/draft', draft: draft
end

json.meta do
  json.total @total
  json.page @page
  json.per_page Api::V1::Accounts::Webmail::BaseController::PER_PAGE
end
