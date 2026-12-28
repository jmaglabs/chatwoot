# frozen_string_literal: true

FactoryBot.define do
  factory :crm_followup_flow do
    account
    sequence(:name) { |n| "Follow-up #{n}" }
    trigger_type { 'manual' }
    trigger_config { {} }
    stop_on_reply { true }
    active { false }
    steps do
      [
        { 'id' => 'wait_1', 'type' => 'wait', 'amount' => 1, 'unit' => 'days' },
        { 'id' => 'msg_1', 'type' => 'send_message', 'content' => 'Oi {{contact.first_name}}, tudo bem?' }
      ]
    end

    trait :active do
      active { true }
    end
  end

  factory :crm_followup_run do
    association :flow, factory: :crm_followup_flow
    account { flow.account }
    conversation { create(:conversation, account: flow.account) }
    contact { conversation.contact }
    status { :running }
    cursor { { 'step_id' => flow.graph.first_step_id } }
    start_reason { 'manual' }
  end
end
