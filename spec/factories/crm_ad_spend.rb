# frozen_string_literal: true

# Made-up ad accounts and numbers.
FactoryBot.define do
  factory :crm_ad_account do
    account
    platform { 'meta' }
    sequence(:external_id) { |n| (900_000_000 + n).to_s }
    name { 'Conta de teste' }
    currency { 'BRL' }
    time_zone { 'America/Sao_Paulo' }
    enabled { true }
  end

  factory :crm_ad_spend do
    ad_account { association(:crm_ad_account) }
    account { ad_account.account }
    platform { ad_account.platform }
    currency { ad_account.currency }
    date { Date.current }
    external_campaign_id { '7001' }
    campaign_name { 'Campanha de teste' }
    external_adset_id { '8001' }
    adset_name { 'Conjunto de teste' }
    sequence(:external_ad_id) { |n| (600_000 + n).to_s }
    ad_name { 'Anúncio de teste' }
    spend { 10 }
  end
end
