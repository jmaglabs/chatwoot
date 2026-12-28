require 'rails_helper'

RSpec.describe 'Messenger profile API', type: :request do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:inbox) { create(:inbox, account: account, channel: create(:channel_facebook_page, account: account)) }
  let(:profile_url) { 'https://graph.facebook.com/v18.0/me/messenger_profile' }

  before do
    stub_request(:post, %r{graph.facebook.com/.*/subscribed_apps})
    stub_request(:post, profile_url).to_return_json(body: { result: 'success' })
    stub_request(:delete, profile_url).to_return_json(body: { result: 'success' })
  end

  def url(target = inbox)
    "/api/v1/accounts/#{account.id}/inboxes/#{target.id}/messenger_profile"
  end

  def change(user: admin, **profile)
    patch url, params: { messenger_profile: profile }, headers: user.create_new_auth_token, as: :json
  end

  it 'shows it off at first and saves what the administrator turns on' do
    get url, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload']).to eq('enabled' => false, 'greeting' => '', 'questions' => [], 'menu' => [])

    change(enabled: true, greeting: 'Oi!', questions: ['Qual o horário?'], menu: [{ title: 'Site', url: 'https://loja.example.com', other: 1 }])

    expect(response).to have_http_status(:success)
    expect(response.parsed_body['payload'])
      .to eq('enabled' => true, 'greeting' => 'Oi!', 'questions' => ['Qual o horário?'],
             'menu' => [{ 'title' => 'Site', 'url' => 'https://loja.example.com' }])
  end

  it 'refuses what is not a profile' do
    patch url, params: { messenger_profile: 'text' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity).or have_http_status(:bad_request)
  end

  it 'tells in plain words what is wrong, with the limit or with the refusal of Meta' do
    change(enabled: true, questions: ['a' * 81])
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body).to eq('message' => 'Cada pergunta pronta pode ter até 80 caracteres.')

    stub_request(:post, profile_url).to_return_json(status: 400, body: { error: { code: 190, message: 'expired' } })
    change(enabled: true, greeting: 'Oi!')
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body).to eq('message' => 'O Facebook desconectou esta Página. Conecte de novo para salvar.', 'reconnect' => true)
  end

  it 'is only for administrators' do
    member = create(:user, account: account, role: :agent)
    create(:inbox_member, inbox: inbox, user: member)

    get url, headers: member.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)

    change(user: member, enabled: true)
    expect(response).to have_http_status(:unauthorized)
    expect(a_request(:any, profile_url)).not_to have_been_made
  end

  it 'does not exist for another channel or another account' do
    [create(:inbox, account: account), create(:inbox, channel: create(:channel_facebook_page))].each do |other|
      get url(other), headers: admin.create_new_auth_token
      expect(response).to have_http_status(:not_found)
    end
  end
end
