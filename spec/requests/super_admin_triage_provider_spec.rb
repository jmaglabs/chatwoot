require 'rails_helper'

RSpec.describe 'Super Admin Captain settings', type: :request do
  let(:path) { '/super_admin/app_config?config=captain' }

  before { sign_in(create(:super_admin), scope: :super_admin) }

  it 'keeps the saved Captain key out of the form and leaves the CRM AI provider to each account' do
    post path, params: { app_config: { CAPTAIN_OPEN_AI_API_KEY: 'fixture-captain-key', CAPTAIN_OPEN_AI_MODEL: 'fixture-model' } }
    expect(response).to have_http_status(:redirect)

    with_modified_env(DEFAULT_LOCALE: 'pt_BR') do
      post path, params: { app_config: { CAPTAIN_OPEN_AI_API_KEY: '', CAPTAIN_OPEN_AI_MODEL: 'fixture-model-2' } }
    end
    # Captain keys need a restart to apply, so the page says so.
    expect(flash[:success]).to start_with('Configurações salvas com sucesso')
    expect(InstallationConfig.find_by!(name: 'CAPTAIN_OPEN_AI_API_KEY').value).to eq('fixture-captain-key')
    expect(InstallationConfig.find_by!(name: 'CAPTAIN_OPEN_AI_MODEL').value).to eq('fixture-model-2')

    with_modified_env(DEFAULT_LOCALE: 'pt_BR') { get path }
    expect(response.body).to include('Agentes de IA &gt; Provedor')
    expect(response.body).not_to include('fixture-captain-key', 'Provedor da triagem')
  end

  it 'no longer accepts the old platform-wide CRM triage provider settings' do
    post path, params: { app_config: { CRM_TRIAGE_PROVIDER: 'anthropic', CRM_TRIAGE_ANTHROPIC_API_KEY: 'fixture-anthropic-key' } }

    expect(InstallationConfig.where(name: %w[CRM_TRIAGE_PROVIDER CRM_TRIAGE_ANTHROPIC_API_KEY])).to be_empty
  end

  it 'rejects a model id with spaces' do
    post path, params: { app_config: { CAPTAIN_OPEN_AI_MODEL: 'not a model' } }

    expect(flash[:alert]).to be_present
    expect(InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_MODEL')&.value).not_to eq('not a model')
  end

  it 'saves CRM AI prices only when they are a JSON object' do
    post path, params: { app_config: { CRM_AI_PRICING: '[1, 2]' } }
    expect(flash[:alert]).to be_present
    expect(InstallationConfig.find_by(name: 'CRM_AI_PRICING')&.value).to be_blank

    post path, params: { app_config: { CRM_AI_PRICING: '{not json' } }
    expect(flash[:alert]).to be_present

    pricing = { usd_brl: 5.5, models: { 'fixture-model' => { input: 1, output: 2 } } }.to_json
    post path, params: { app_config: { CRM_AI_PRICING: pricing } }
    expect(flash[:notice]).to be_present
    expect(Crm::Ai::Pricing.usd_brl).to eq(BigDecimal('5.5'))
  end

  it 'rejects a settings payload that is not an object' do
    post path, params: { app_config: %w[anthropic gemini] }, as: :json

    expect(response).to have_http_status(:unprocessable_content)
  end
end
