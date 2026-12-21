FactoryBot.define do
  factory :macro_run do
    account
    conversation { association(:conversation, account: account) }
    macro { association(:macro, account: account, actions: actions) }
    user { association(:user, account: account, role: :administrator) }
    macro_name { 'Fechar sem resposta' }
    actions do
      [
        { 'action_name' => 'wait_for_silence', 'action_params' => %w[2 hours] },
        { 'action_name' => 'resolve_conversation', 'action_params' => [] }
      ]
    end
    status { :waiting }
    waiting_since { Time.current }
    wake_at { 2.hours.from_now }
    since_message_id { 0 }
  end
end
