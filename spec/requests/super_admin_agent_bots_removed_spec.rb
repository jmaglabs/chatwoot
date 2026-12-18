require 'rails_helper'

# Bots belong to each account and are managed there. Super Admin has no bots page.
RSpec.describe 'Super Admin without agent bots', type: :request do
  let!(:agent_bot) { create(:agent_bot) }

  context 'when signed in as a super admin' do
    before { sign_in(create(:super_admin), scope: :super_admin) }

    it 'sends the old pages to the dashboard' do
      ['', '/new', "/#{agent_bot.id}", "/#{agent_bot.id}/edit"].each do |page|
        get "/super_admin/agent_bots#{page}"

        expect(response).to have_http_status(:found)
        expect(response).to redirect_to('/super_admin')
      end
    end

    it 'does not create, change or delete bots' do
      post '/super_admin/agent_bots', params: { agent_bot: { name: 'Global bot' } }
      expect(response).to have_http_status(:not_found)

      patch "/super_admin/agent_bots/#{agent_bot.id}", params: { agent_bot: { name: 'Renamed' } }
      expect(response).to have_http_status(:not_found)

      delete "/super_admin/agent_bots/#{agent_bot.id}"
      expect(response).to have_http_status(:not_found)

      expect(AgentBot.pluck(:id, :name)).to eq([[agent_bot.id, agent_bot.name]])
    end

    it 'shows no bots item in the menu or in the command bar' do
      with_modified_env(DEFAULT_LOCALE: 'pt_BR') { get '/super_admin' }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('/super_admin/platform_apps', 'Aplicativos da plataforma')
      expect(response.body).not_to include('super_admin/agent_bots', 'Robôs', 'agent bot')
    end

    it 'still lists and shows access tokens owned by a bot' do
      get '/super_admin/access_tokens'
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(agent_bot.access_token.token)
      expect(response.body).not_to include('super_admin/agent_bots')

      get "/super_admin/access_tokens/#{agent_bot.access_token.id}"
      expect(response).to have_http_status(:ok)
    end
  end

  it 'asks a signed-out visitor to sign in' do
    get '/super_admin/agent_bots'
    follow_redirect!

    expect(response).to redirect_to('/super_admin/sign_in')
  end
end
