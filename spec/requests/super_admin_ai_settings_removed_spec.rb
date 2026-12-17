require 'rails_helper'

# AI provider, keys, models and addresses belong to each account
# (Configurações > Inteligência artificial). Super Admin has no AI page.
RSpec.describe 'Super Admin without AI settings', type: :request do
  let(:path) { '/super_admin/app_config?config=captain' }

  before { sign_in(create(:super_admin), scope: :super_admin) }

  it 'sends the old AI page to the settings list' do
    get path

    expect(response).to redirect_to('/super_admin/settings')
  end

  it 'does not save AI keys sent to the old page' do
    post path, params: { app_config: { CAPTAIN_OPEN_AI_API_KEY: 'fixture-captain-key', CAPTAIN_OPENROUTER_API_KEY: 'fixture-router-key',
                                       CRM_TRIAGE_PROVIDER: 'anthropic' } }

    expect(response).to redirect_to('/super_admin/settings')
    expect(InstallationConfig.where(name: %w[CAPTAIN_OPEN_AI_API_KEY CAPTAIN_OPENROUTER_API_KEY CRM_TRIAGE_PROVIDER])).to be_empty
  end

  it 'shows no AI item in the settings menu' do
    with_modified_env(DEFAULT_LOCALE: 'pt_BR') { get '/super_admin/settings' }

    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include('config=captain', 'Inteligência artificial')
  end

  it 'keeps the general page free of AI settings' do
    get '/super_admin/app_config?config=general'

    expect(response.body).not_to include('CAPTAIN_OPEN_AI_API_KEY', 'CAPTAIN_OPENROUTER_API_KEY', 'CRM_TRIAGE_PROVIDER')
  end
end
