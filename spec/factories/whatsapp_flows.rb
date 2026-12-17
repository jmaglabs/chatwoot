FactoryBot.define do
  factory :whatsapp_flow do
    inbox { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox }
    account { inbox.account }
    sequence(:flow_id) { |n| "10000#{n}" }
    sequence(:name) { |n| "Cadastro #{n}" }
    status { 'PUBLISHED' }
    categories { ['SIGN_UP'] }
    screens { [{ 'id' => 'WELCOME', 'title' => 'Boas-vindas' }, { 'id' => 'DETAILS', 'title' => 'Seus dados' }] }
    field_labels { { 'full_name' => 'Nome completo', 'email' => 'E-mail', 'plan' => 'Plano' } }
    field_options { { 'plan' => { '0_basic' => 'Básico', '1_pro' => 'Profissional' } } }
  end
end
