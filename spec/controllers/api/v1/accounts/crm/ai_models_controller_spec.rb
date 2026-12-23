require 'rails_helper'

# The public list of OpenRouter models is faked with WebMock: invented models and prices.
RSpec.describe 'CRM AI models API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:member) { create(:user, account: account, role: :agent) }
  let(:other_admin) { create(:user, account: create(:account), role: :administrator) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_models" }

  around do |example|
    WebMock.disable_net_connect!
    example.run
  ensure
    WebMock.disable_net_connect!(allow_localhost: true)
  end

  it 'lists the OpenRouter chat models with their prices per million tokens, without a key' do
    request = stub_openrouter_models(openrouter_model('acme/luna-mini', prompt: '0.000003', completion: '0.000015'),
                                     openrouter_model('acme/painter', outputs: %w[image]))

    get path, params: { provider: 'openrouter' }, headers: admin.create_new_auth_token

    expect(response).to have_http_status(:ok)
    body = response.parsed_body
    expect(body['error_code']).to be_nil
    expect(body['models'].pluck('id')).to eq(['acme/luna-mini'])
    expect(body['models'].first).to include('input_price' => 3.0, 'output_price' => 15.0, 'images' => true, 'tools' => true)
    expect(request.with { |req| !req.headers.key?('Authorization') }).to have_been_made.once
  end

  it 'says when OpenRouter did not answer' do
    stub_openrouter_models(status: 503)

    get path, params: { provider: 'openrouter' }, headers: admin.create_new_auth_token

    expect(response.parsed_body).to eq('models' => [], 'error_code' => 'unavailable')
  end

  it 'answers not found for another provider' do
    get path, params: { provider: 'openai' }, headers: admin.create_new_auth_token

    expect(response).to have_http_status(:not_found)
  end

  it 'is for administrators of the account, with the module on' do
    stub_openrouter_models(openrouter_model('acme/luna-mini'))

    get path, params: { provider: 'openrouter' }, headers: member.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)

    get path, params: { provider: 'openrouter' }, headers: other_admin.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)

    account.disable_features!('ai_agents')
    get path, params: { provider: 'openrouter' }, headers: admin.create_new_auth_token
    expect(response).to have_http_status(:forbidden)
  end
end
