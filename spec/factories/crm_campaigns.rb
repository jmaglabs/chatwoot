# frozen_string_literal: true

FactoryBot.define do
  factory :crm_campaign do
    account
    sequence(:name) { |n| "Campanha #{n}" }
    kind { 'message' }
    content { 'Oi {{contact.first_name}}, tudo bem?' }
    audience { { 'funnel_id' => create(:crm_funnel, account: account).id } }

    trait :flow do
      kind { 'flow' }
      content { nil }
      followup_flow { create(:crm_followup_flow, :active, account: account) }
    end
  end

  factory :crm_campaign_recipient do
    association :campaign, factory: :crm_campaign
    account { campaign.account }
    conversation { create(:conversation, account: campaign.account) }
    contact { conversation.contact }
    status { 'pending' }
  end
end
