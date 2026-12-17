require 'rails_helper'

# Label and priority suggestions use the account's OpenRouter key only.
RSpec.describe 'Conversation suggestions without an AI key', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :administrator) }
  let(:conversation) { create(:conversation, account: account) }

  before do
    account.enable_features!('captain_classifier')
    create(:inbox_member, user: agent, inbox: conversation.inbox)
    create(:installation_config, name: 'CAPTAIN_OPENROUTER_API_KEY', value: 'fixture-instance-key')
  end

  it 'asks to set up the key in the account settings and calls no AI' do
    get "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/suggestions/priority",
        headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body).to eq('error' => I18n.t('captain.api_key_missing'), 'error_code' => 'api_key_missing')
    expect(a_request(:any, /openrouter/)).not_to have_been_made
  end
end
