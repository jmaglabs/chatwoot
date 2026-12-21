FactoryBot.define do
  factory :twilio_voice_menu do
    account
    sequence(:name) { |n| "[TESTE] Menu #{n}" }
    greeting { 'Para vendas tecle 1.' }
    options { [{ 'digit' => '1', 'label' => 'Vendas', 'action' => 'inbox' }] }
  end
end
