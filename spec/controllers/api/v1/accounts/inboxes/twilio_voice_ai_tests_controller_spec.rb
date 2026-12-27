require 'rails_helper'

RSpec.describe 'Browser test of the AI of a Twilio voice inbox API', type: :request do
  include_context 'with Twilio voice encryption'

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent_user) { create(:user, account: account, role: :agent) }
  let(:channel) { create(:channel_twilio_voice, account: account) }
  let(:inbox) { channel.inbox }
  let(:ai_agent) { create(:crm_ai_agent, account: account, name: 'Sofia', instructions: 'Atenda a Loja Exemplo.') }
  let(:base_path) { "/api/v1/accounts/#{account.id}/inboxes/#{inbox.id}/twilio_voice_ai_test" }
  let(:secret_request) do
    stub_request(:post, 'https://api.openai.com/v1/realtime/client_secrets')
      .with(headers: { 'Authorization' => 'Bearer fixture-openai-key' })
      .to_return(status: 200, body: { value: 'ek_fixture', expires_at: 1_900_000_000, session: { type: 'realtime' } }.to_json)
  end

  before do
    create(:crm_ai_setting, :active, account: account)
    CrmAiAgentInbox.create!(crm_ai_agent: ai_agent, inbox: inbox)
    allow(Crm::Ai::AccountProvider).to receive(:key_for).and_return(instance_double(CrmAiProviderKey, api_key: 'fixture-openai-key',
                                                                                                      api_base_url: nil))
    channel.update!(ai_voice_settings: { greeting: 'Olá, aqui é a Sofia.', voice: 'cedar', max_seconds: 120 })
  end

  def start_test(user = admin)
    post base_path, headers: user.create_new_auth_token, as: :json
  end

  it 'gives the administrator a short-lived secret with the call instructions, also while the AI is off' do
    secret_request

    start_test

    expect(response).to have_http_status(:ok)
    body = response.parsed_body
    expect(body).to include('client_secret' => 'ek_fixture', 'model' => 'gpt-realtime-2.1-mini', 'agent_name' => 'Sofia', 'max_seconds' => 120)
    expect(body['opening']['instructions']).to include('Olá, aqui é a Sofia.')
    expect(body['farewells'].keys).to eq(%w[handoff ended])
    expect(body.to_json).not_to include('fixture-openai-key')
    expect(secret_request.with do |request|
      sent = JSON.parse(request.body)
      sent.dig('expires_after', 'seconds') == 60 && sent.dig('session', 'audio', 'output', 'voice') == 'cedar' &&
        sent.dig('session', 'instructions').include?('Atenda a Loja Exemplo.') &&
        sent.dig('session', 'tools').pluck('name') == %w[transfer_to_human end_call]
    end).to have_been_requested
  end

  it 'says why the AI cannot answer the test, and refuses agents' do
    allow(Crm::Ai::AccountProvider).to receive(:key_for).and_return(nil)
    start_test
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['error']).to eq('no_key')

    start_test(agent_user)
    expect(response).to have_http_status(:unauthorized)
  end

  it 'reports a provider refusal without the details' do
    stub_request(:post, 'https://api.openai.com/v1/realtime/client_secrets').to_return(status: 401, body: { error: { message: 'bad key' } }.to_json)

    start_test

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['error']).to eq('provider_error')
  end

  it 'saves the cost of the test once in the AI usage' do
    secret_request
    start_test
    token = response.parsed_body['test_token']
    usage = { responses: [{ input_tokens: 1000, output_tokens: 500 }], transcriptions: [{ type: 'duration', seconds: 60 }] }

    2.times { post "#{base_path}/finish", params: { test_token: token, usage: usage }, headers: admin.create_new_auth_token, as: :json }

    expect(response.parsed_body['saved']).to be(false)
    row = CrmAiUsage.where(feature: 'voice_call_test').sole
    # 1000 × 10 + 500 × 20 = 20000 USD/1M → 2 cents; one minute of transcription → 0.3 cent
    expect(row).to have_attributes(account_id: account.id, input_tokens: 1000, output_tokens: 500, cost_cents: BigDecimal('2.3'),
                                   source_type: 'CrmAiAgent', source_id: ai_agent.id, provider: 'openai')
  end

  it 'ignores a forged test token' do
    post "#{base_path}/finish", params: { test_token: 'forged', usage: { responses: [{ output_tokens: 1 }] } },
                                headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body['saved']).to be(false)
    expect(CrmAiUsage.where(feature: 'voice_call_test')).to be_empty
  end
end
