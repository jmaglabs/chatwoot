require 'rails_helper'

RSpec.describe 'Twilio voice menus API', type: :request do
  include_context 'with Twilio voice encryption'

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:base_url) { "/api/v1/accounts/#{account.id}/twilio_voice_menus" }
  let(:team) { create(:team, account: account, name: 'Vendas') }
  let(:menu_params) do
    { name: '[TESTE] Principal', greeting: 'Tecle 1 para vendas.', timeout_seconds: 6, max_attempts: 2,
      options: [{ digit: '1', label: 'Vendas', action: 'team', target_id: team.id }],
      fallback: { action: 'message', message: 'Ligue mais tarde.' } }
  end

  it 'is only for administrators' do
    get base_url, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)

    post base_url, params: { twilio_voice_menu: menu_params }, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
    expect(TwilioVoiceMenu.count).to eq(0)
  end

  it 'creates, edits, duplicates and deletes a menu' do
    post base_url, params: { twilio_voice_menu: menu_params }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    id = response.parsed_body['id']
    expect(response.parsed_body).to include('name' => '[TESTE] Principal', 'timeout_seconds' => 6, 'max_attempts' => 2, 'inboxes' => [])
    expect(response.parsed_body['fallback']).to eq('action' => 'message', 'target_id' => nil, 'message' => 'Ligue mais tarde.', 'number' => '')

    patch "#{base_url}/#{id}", params: { twilio_voice_menu: { greeting: 'Novo texto.' } }, headers: admin.create_new_auth_token, as: :json
    expect(TwilioVoiceMenu.find(id).greeting).to eq('Novo texto.')

    post "#{base_url}/#{id}/duplicate", headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['name']).to eq('[TESTE] Principal (copy)')

    delete "#{base_url}/#{id}", headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    expect(account.twilio_voice_menus.pluck(:name)).to eq(['[TESTE] Principal (copy)'])
  end

  it 'keeps the voicemail and forward keys, refusing a number without country code' do
    options = [{ digit: '1', label: 'Recado', action: 'voicemail' },
               { digit: '2', label: 'Plantão', action: 'forward', number: '11 99999-0000' }]
    post base_url, params: { twilio_voice_menu: menu_params.merge(options: options) }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['codes']).to eq(['options.invalid_number'])

    options[1][:number] = '+55 11 99999-0000'
    post base_url, params: { twilio_voice_menu: menu_params.merge(options: options) }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['options'].pluck('action', 'number')).to eq([['voicemail', ''], ['forward', '+5511999990000']])
  end

  it 'attaches and removes an own recording of the greeting' do
    menu = create(:twilio_voice_menu, account: account)
    url = "#{base_url}/#{menu.id}/greeting_audio"
    audio = Rack::Test::UploadedFile.new(StringIO.new('ID3 fake'), 'audio/mpeg', original_filename: 'saudacao.mp3')

    post url, params: { audio: audio }, headers: agent.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)

    text = Rack::Test::UploadedFile.new(StringIO.new('oi'), 'text/plain', original_filename: 'nota.txt')
    post url, params: { audio: text }, headers: admin.create_new_auth_token
    expect(response.parsed_body['codes']).to eq(['greeting_audio.invalid_audio_type'])
    expect(menu.reload.greeting_audio).not_to be_attached

    post url, params: { audio: audio }, headers: admin.create_new_auth_token
    expect(response.parsed_body['greeting_audio']).to include('filename' => 'saudacao.mp3')
    expect(menu.reload.greeting_audio).to be_attached

    delete url, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['greeting_audio']).to be_nil
  end

  it 'answers codes the screen translates' do
    post base_url, params: { twilio_voice_menu: menu_params.merge(name: '', options: [{ digit: '1', label: 'A', action: 'team' }]) },
                   headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['codes']).to include('name.blank', 'options.invalid_team')
  end

  it 'lists the inboxes that answer with each menu' do
    menu = create(:twilio_voice_menu, account: account, name: 'A')
    channel = create(:channel_twilio_voice, account: account)
    channel.update!(menu_settings: { menu_id: menu.id })

    get base_url, headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body['payload'].first['inboxes'])
      .to eq([{ 'id' => channel.inbox.id, 'name' => channel.inbox.name, 'after_hours' => false }])
  end

  it 'never shows or changes the menus of another account' do
    foreign = create(:twilio_voice_menu, account: create(:account), name: 'Outra')

    get base_url, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['payload']).to eq([])

    patch "#{base_url}/#{foreign.id}", params: { twilio_voice_menu: { name: 'X' } }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
    delete "#{base_url}/#{foreign.id}", headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
    expect(foreign.reload.name).to eq('Outra')
  end

  it 'turns the menu of an inbox on in its settings, with the after-hours message' do
    menu = create(:twilio_voice_menu, account: account)
    channel = create(:channel_twilio_voice, account: account)
    settings = { menu_id: menu.id, after_hours: 'message', after_hours_message: 'Voltamos às 8h.' }

    patch "/api/v1/accounts/#{account.id}/inboxes/#{channel.inbox.id}",
          params: { channel: { menu_settings: settings } }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['menu_settings']).to eq('menu_id' => menu.id, 'after_hours' => 'message', 'after_hours_menu_id' => nil,
                                                        'after_hours_message' => 'Voltamos às 8h.', 'no_answer' => 'missed',
                                                        'no_answer_message' => '')
    expect(channel.reload.menu.menu_id).to eq(menu.id)
  end

  it 'keeps an inbox from using a menu of another account' do
    foreign = create(:twilio_voice_menu, account: create(:account))
    channel = create(:channel_twilio_voice, account: account)

    expect(channel.update(menu_settings: { menu_id: foreign.id })).to be(false)
  end
end
