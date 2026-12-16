# frozen_string_literal: true

FactoryBot.define do
  factory :crm_send_setting do
    account
  end

  factory :crm_contact_opt_out do
    contact
    reason { 'manual' }

    after(:build) do |opt_out|
      opt_out.account ||= opt_out.contact.account
    end
  end
end
