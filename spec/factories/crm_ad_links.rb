# frozen_string_literal: true

# Made-up links, numbers and texts.
FactoryBot.define do
  factory :crm_ad_link do
    account
    inbox { association(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false).inbox }
    name { 'Campanha de teste' }
    title { 'Loja de teste' }
    message { 'Olá! Vi o anúncio e quero saber mais.' }
  end

  factory :crm_ad_link_click do
    ad_link { association(:crm_ad_link) }
    sequence(:code) { |n| "G#{n.to_s(7).rjust(7, '0').tr('0-6', '2-8')}" }
  end
end
