require 'rails_helper'

RSpec.describe 'Inbox WhatsApp template usage API', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end
  let(:inbox) { channel.inbox }
  let(:url) { "/api/v1/accounts/#{account.id}/inboxes/#{inbox.id}/whatsapp_template_usage" }

  before do
    channel.update_columns(message_templates: [{ name: 'lembrete', language: 'pt_BR' }]) # rubocop:disable Rails/SkipsModelValidations
    create(:message, account: account, inbox: inbox, conversation: create(:conversation, account: account, inbox: inbox),
                     message_type: :outgoing, sender: agent, content: 'Olá, cliente',
                     additional_attributes: { template_params: { name: 'lembrete', language: 'pt_BR', processed_params: { body: { '1': 'Ana' } } } })
  end

  it 'gives name, language and counts, and nothing else, to an agent of the inbox', :aggregate_failures do
    create(:inbox_member, user: agent, inbox: inbox)

    get url, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq(
      'payload' => [{ 'name' => 'lembrete', 'language' => 'pt_BR', 'recent_count' => 1, 'total_count' => 1 }]
    )
  end

  it 'refuses an agent who does not see the inbox' do
    get url, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unauthorized)
  end

  it 'refuses a person of another account, and does not find the inbox in their own', :aggregate_failures do
    other = create(:user, account: create(:account), role: :administrator)

    get url, headers: other.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)

    get "/api/v1/accounts/#{other.accounts.first.id}/inboxes/#{inbox.id}/whatsapp_template_usage", headers: other.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
  end

  it 'refuses who is not signed in' do
    get url, as: :json

    expect(response).to have_http_status(:unauthorized)
  end
end
