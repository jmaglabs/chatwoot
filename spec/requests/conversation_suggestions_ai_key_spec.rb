require 'rails_helper'

# Label and priority suggestions use the account's own AI key, switch and monthly limit.
RSpec.describe 'Conversation suggestions and the account AI settings', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :administrator) }
  let(:conversation) { create(:conversation, account: account) }

  include_context 'with CRM AI account key encryption'

  before do
    account.enable_features!('captain_classifier')
    create(:inbox_member, user: agent, inbox: conversation.inbox)
    create(:installation_config, name: 'CAPTAIN_OPENROUTER_API_KEY', value: 'fixture-instance-key')
  end

  def ask_priority
    get "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/suggestions/priority",
        headers: agent.create_new_auth_token, as: :json
  end

  def expect_blocked(error_code)
    ask_priority

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body).to eq('error' => I18n.t("captain.#{error_code}"), 'error_code' => error_code)
    expect(a_request(:any, /openrouter|openai/)).not_to have_been_made
  end

  it 'asks to set up the key in the account settings and calls no AI' do
    expect_blocked('api_key_missing')
  end

  it 'stays off without a provider for AI without an agent, even with a key saved' do
    create(:crm_ai_setting, :active, account: account)
    create(:crm_ai_provider_key, account: account)

    expect_blocked('api_key_missing')
  end

  it 'says the AI of the account is off' do
    create(:crm_ai_setting, :with_api_key, account: account, enabled: false)

    expect_blocked('disabled')
  end

  it 'says the monthly limit was reached' do
    create(:crm_ai_setting, :active, :with_api_key, account: account, monthly_budget_cents: 10)
    create(:crm_ai_usage, account: account, cost_cents: 11)

    expect_blocked('over_budget')
  end

  it 'says the same when only the cost of this call would pass the limit' do
    create(:crm_ai_setting, :active, :with_api_key, account: account, monthly_budget_cents: 10)
    create(:crm_ai_usage, account: account, cost_cents: 10)
    create(:message, account: account, inbox: conversation.inbox, conversation: conversation, message_type: :incoming)

    expect_blocked('over_budget')
  end

  it 'answers with the suggestion' do
    create(:crm_ai_setting, :active, :with_api_key, account: account)
    allow(Captain::ConversationClassifierService).to receive(:new)
      .and_return(instance_double(Captain::ConversationClassifierService, priority: { priority: 'low' }))

    ask_priority

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq('priority' => 'low')
  end

  it 'answers 422 without an error code when the AI fails' do
    create(:crm_ai_setting, :active, :with_api_key, account: account)
    service = instance_double(Captain::ConversationClassifierService)
    allow(service).to receive(:priority).and_raise(Captain::ConversationClassifierService::Error, 'timeout')
    allow(Captain::ConversationClassifierService).to receive(:new).and_return(service)

    ask_priority

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body).to eq('error' => 'timeout')
  end
end
