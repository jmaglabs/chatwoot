# frozen_string_literal: true

FactoryBot.define do
  factory :crm_meta_connection do
    account

    trait :configured do
      access_token { 'EAAtesttoken123' }
      token_status { 'ok' }
      terms_version { CrmMetaConnection::TERMS_VERSION }
      terms_accepted_at { Time.current }
    end
  end

  factory :crm_meta_dataset do
    inbox { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox }
    dataset_id { '111222333444' }

    after(:build) do |dataset|
      dataset.account ||= dataset.inbox.account
    end
  end
end
