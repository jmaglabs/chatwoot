# frozen_string_literal: true

FactoryBot.define do
  factory :crm_knowledge_item do
    account
    sequence(:title) { |n| "Artigo #{n}" }
    content { 'Entregamos em todo o Brasil em até 5 dias úteis.' }
  end

  factory :crm_contact_memory do
    account
    contact { association :contact, account: account }
    content { 'Prefere ser atendido pela manhã.' }
  end

  factory :crm_contact_owner do
    account
    contact { association :contact, account: account }
    user { association :user, account: account }
  end

  factory :crm_knowledge_suggestion do
    account
    sequence(:title) { |n| "Sugestão #{n}" }
    content { 'Trocas em até 30 dias com a nota fiscal.' }

    trait :contact_memory do
      kind { 'contact_memory' }
      title { nil }
      contact { association :contact, account: account }
      content { 'Prefere falar depois das 18h.' }
    end

    trait :instruction do
      kind { 'instruction' }
      title { 'Pedidos de troca' }
      crm_ai_agent { association :crm_ai_agent, account: account }
      content { 'Quando o cliente pedir troca, peça o número do pedido antes de passar para uma pessoa.' }
    end
  end
end
