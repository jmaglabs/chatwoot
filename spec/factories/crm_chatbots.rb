# frozen_string_literal: true

FactoryBot.define do
  factory :crm_chatbot do
    account
    sequence(:name) { |n| "Chatbot #{n}" }
    enabled { true }

    transient do
      # The published flow and the inbox where it answers.
      flow { nil }
      inbox { nil }
    end

    after(:create) do |chatbot, evaluator|
      if evaluator.flow
        version = create(:crm_chatbot_version, chatbot: chatbot, flow: evaluator.flow)
        chatbot.update!(published_version: version)
      end
      chatbot.chatbot_inboxes.create!(inbox: evaluator.inbox) if evaluator.inbox
    end
  end

  factory :crm_chatbot_version do
    association :chatbot, factory: :crm_chatbot
    sequence(:number)
    flow { { 'triggers' => [{ 'type' => 'any_message' }], 'start' => 'b1', 'blocks' => [{ 'id' => 'b1', 'type' => 'message', 'text' => 'Oi!' }] } }
  end
end
