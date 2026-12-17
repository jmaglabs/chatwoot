require 'rails_helper'

RSpec.describe 'Public video call page', type: :request do
  let(:agent) { create(:user, name: 'Ana Atendente', display_name: 'Ana') }
  let(:call) { create(:conversation_video_call, created_by: agent) }

  it 'renders the room for a valid token without exposing conversation data' do
    get "/video-call/#{call.token}"

    expect(response).to have_http_status(:ok)
    expect(response.headers['Referrer-Policy']).to eq('no-referrer')
    expect(response.headers['X-Robots-Tag']).to include('noindex')
    expect(response.body).to include('"available":true', '"agentName":"Ana"', call.token)
    expect(response.body).not_to include(call.conversation.contact.name.to_s)
  end

  it 'shows the unavailable page for unknown, malformed, expired or ended rooms' do
    call.update!(expires_at: 1.minute.ago)
    ['a' * 64, 'abc', call.token].each do |token|
      get "/video-call/#{token}"

      expect(response).to have_http_status(:not_found)
      expect(response.body).to include('"available":false')
      expect(response.body).not_to include(call.token)
    end
  end
end
