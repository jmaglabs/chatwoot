json.payload do
  json.array! @support_cases, partial: 'api/v1/accounts/support_cases/support_case', as: :support_case
end
json.next_page @support_cases.next_page
