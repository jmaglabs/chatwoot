# frozen_string_literal: true

FactoryBot.define do
  factory :crm_knowledge_item do
    account
    sequence(:title) { |n| "Artigo #{n}" }
    content { 'Entregamos em todo o Brasil em até 5 dias úteis.' }
  end

  # With `text`, the file is ready and its pieces are saved, as one kept from before the topics.
  factory :crm_knowledge_file do
    account
    sequence(:name) { |n| "arquivo-#{n}.txt" }
    kind { 'txt' }
    byte_size { 10 }
    transient { text { nil } }

    after(:build) do |file|
      file.file.attach(io: StringIO.new('conteúdo'), filename: file.name, content_type: 'text/plain', identify: false) unless file.file.attached?
    end

    after(:create) do |file, context|
      next unless context.text

      Crm::Knowledge::FileImport.new(file).send(:save, { text: context.text })
      file.update!(status: CrmKnowledgeFile::READY, topics_draft: nil)
    end
  end

  factory :crm_company_memory do
    account
    content { 'Atendemos de segunda a sexta, das 9h às 18h.' }
  end

  factory :crm_contact_memory do
    account
    contact { association :contact, account: account }
    content { 'Prefere ser atendido pela manhã.' }

    trait :of_ai do
      source { 'ai' }
      kind { 'fact' }
    end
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

    trait :company_memory do
      kind { 'company_memory' }
      title { nil }
      content { 'Atendemos de segunda a sexta, das 9h às 18h.' }
    end

    trait :canned_response do
      kind { 'canned_response' }
      sequence(:title) { |n| "horario_#{n}" }
      content { 'Atendemos de segunda a sexta, das 9h às 18h.' }
    end

    trait :instruction do
      kind { 'instruction' }
      title { 'Pedidos de troca' }
      crm_ai_agent { association :crm_ai_agent, account: account }
      content { 'Quando o cliente pedir troca, peça o número do pedido antes de passar para uma pessoa.' }
    end
  end
end
