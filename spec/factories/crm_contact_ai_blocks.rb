FactoryBot.define do
  factory :crm_contact_ai_block do
    contact
    account { contact.account }
  end
end
