require 'rails_helper'

RSpec.describe 'Super Admin triage provider settings', type: :request do
  let(:path) { '/super_admin/app_config?config=captain' }

  before { sign_in(create(:super_admin), scope: :super_admin) }

  it 'changes provider and keeps saved credentials out of the rendered form' do
    post path, params: { app_config: { CRM_TRIAGE_PROVIDER: 'anthropic',
                                       CRM_TRIAGE_ANTHROPIC_MODEL: 'fixture-model',
                                       CRM_TRIAGE_ANTHROPIC_API_KEY: 'fixture-anthropic-key' } }
    expect(response).to have_http_status(:redirect)

    with_modified_env(DEFAULT_LOCALE: 'pt_BR') do
      post path, params: { app_config: { CRM_TRIAGE_PROVIDER: 'gemini', CRM_TRIAGE_ANTHROPIC_API_KEY: '' } }
    end
    expect(flash[:notice]).to eq('Configurações salvas com sucesso.')
    expect(InstallationConfig.find_by!(name: 'CRM_TRIAGE_ANTHROPIC_API_KEY').value).to eq('fixture-anthropic-key')

    with_modified_env(DEFAULT_LOCALE: 'pt_BR') { get path }
    expect(response.body).to include('Provedor da triagem', 'OpenAI', 'Anthropic', 'Gemini')
    expect(response.body).not_to include('fixture-anthropic-key')
  end

  it 'rejects an unrecognized provider' do
    post path, params: { app_config: { CRM_TRIAGE_PROVIDER: 'custom' } }
    expect(flash[:alert]).to be_present
    expect(InstallationConfig.find_by(name: 'CRM_TRIAGE_PROVIDER')&.value).not_to eq('custom')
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
