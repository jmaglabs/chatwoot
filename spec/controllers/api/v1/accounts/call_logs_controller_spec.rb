require 'rails_helper'

# Made-up calls only: nothing here reaches Meta or Twilio.
RSpec.describe 'Call logs API', type: :request do
  include_context 'with Twilio voice encryption'

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator, display_name: 'Bia') }
  let(:agent) { create(:user, account: account, role: :agent, display_name: 'Ana') }
  let(:whatsapp_channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end
  let(:whatsapp_inbox) { whatsapp_channel.inbox }
  let(:twilio_inbox) { create(:channel_twilio_voice, account: account).inbox }
  let(:web_inbox) { create(:inbox, account: account) }
  let(:maria) { create(:contact, account: account, name: 'Maria Souza', phone_number: '+5511911112222') }
  let(:joao) { create(:contact, account: account, name: 'João Lima', phone_number: '+5521933334444') }

  def conversation_in(inbox, contact, **attributes)
    create(:conversation, account: account, inbox: inbox, contact: contact, **attributes)
  end

  def whatsapp_call(contact: maria, conversation: conversation_in(whatsapp_inbox, contact), **attributes)
    WhatsappVoiceCall.create!({
      account: account, inbox: whatsapp_inbox, contact: contact, conversation: conversation, provider_call_id: SecureRandom.hex(8),
      status: 'completed', answered_at: 2.hours.ago, ended_at: 2.hours.ago, duration_seconds: 30,
      details: { 'from' => contact.phone_number.delete('+') }
    }.merge(attributes))
  end

  def twilio_call(contact: joao, conversation: conversation_in(twilio_inbox, contact), **attributes)
    create(:twilio_voice_call, { account: account, inbox: twilio_inbox, contact: contact, conversation: conversation,
                                 from_number: contact.phone_number, status: 'completed', answered_at: 2.hours.ago,
                                 ended_at: 2.hours.ago, duration_seconds: 50 }.merge(attributes))
  end

  def video_call(contact: maria, conversation: conversation_in(web_inbox, contact), **attributes)
    create(:conversation_video_call, { conversation: conversation, created_by: agent }.merge(attributes))
  end

  def list(user: admin, **params)
    get "/api/v1/accounts/#{account.id}/call_logs", params: params, headers: user.create_new_auth_token
    expect(response).to have_http_status(:ok)
    response.parsed_body
  end

  def ids(**)
    list(**)['payload'].pluck('id')
  end

  def key(call)
    "#{{ 'WhatsappVoiceCall' => 'whatsapp', 'TwilioVoiceCall' => 'twilio', 'ConversationVideoCall' => 'video' }[call.class.name]}-#{call.id}"
  end

  it 'needs a signed in user of the account' do
    get "/api/v1/accounts/#{account.id}/call_logs"
    expect(response).to have_http_status(:unauthorized)

    get "/api/v1/accounts/#{account.id}/call_logs", headers: create(:user, account: create(:account)).create_new_auth_token
    expect(response).to have_http_status(:unauthorized)
  end

  it 'lists WhatsApp, phone and video calls together, newest first' do
    phone = twilio_call(created_at: 2.days.ago, agent: agent)
    video = video_call(created_at: 1.day.ago, status: :ended, guest_joined_at: 1.day.ago, ended_at: 1.day.ago + 90.seconds)
    whatsapp = whatsapp_call(agent: admin)

    body = list

    expect(body['payload'].pluck('id')).to eq([key(whatsapp), key(video), key(phone)])
    expect(body['payload'][0]).to include(
      'source' => 'whatsapp', 'direction' => 'inbound', 'situation' => 'answered', 'duration_seconds' => 30, 'number' => '+5511911112222',
      'conversation_id' => whatsapp.conversation.display_id, 'agent' => { 'id' => admin.id, 'name' => 'Bia' }
    )
    expect(body['payload'][0]['contact']).to include('id' => maria.id, 'name' => 'Maria Souza')
    expect(body['payload'][0]['inbox']).to include('id' => whatsapp_inbox.id, 'channel_type' => 'Channel::Whatsapp', 'provider' => 'whatsapp_cloud')
    expect(body['payload'][1]).to include('source' => 'video', 'direction' => 'outbound', 'situation' => 'answered', 'duration_seconds' => 90,
                                          'agent' => { 'id' => agent.id, 'name' => 'Ana' }, 'recording' => 'unsupported')
    expect(body['payload'][2]).to include('source' => 'twilio', 'number' => '+5521933334444', 'transcript' => 'unsupported')
    expect(body['meta']['totals']).to eq('total' => 3, 'answered' => 3, 'missed' => 0, 'avg_duration' => 57)
  end

  it 'shows the keys a caller pressed in the menu of a phone call' do
    twilio_call(agent: agent, details: { 'menu' => { 'choices' => [{ 'digit' => '2', 'label' => 'Suporte', 'menu_id' => 1 }] } })

    expect(list['payload'].first).to include('source' => 'twilio', 'menu_choice' => '2 · Suporte')
  end

  it 'uses the same situations for every kind of call' do
    situations = {
      whatsapp_call(status: 'missed', answered_at: nil, duration_seconds: nil) => 'missed',
      whatsapp_call(status: 'missed', answered_at: nil, duration_seconds: nil, direction: 'outbound') => 'no_answer',
      whatsapp_call(status: 'rejected', answered_at: nil, duration_seconds: nil) => 'rejected',
      whatsapp_call(status: 'in_progress', ended_at: nil, duration_seconds: nil) => 'live',
      twilio_call(status: 'failed', answered_at: nil, duration_seconds: nil) => 'failed',
      twilio_call(status: 'failed') => 'answered',
      video_call => 'live',
      video_call(expires_at: 1.minute.ago) => 'no_answer',
      video_call(status: :ended, ended_at: Time.current) => 'no_answer',
      video_call(status: :ended, guest_joined_at: 5.minutes.ago, ended_at: Time.current) => 'answered'
    }

    expect(list['payload'].to_h { |row| row.values_at('id', 'situation') }).to eq(situations.transform_keys { |call| key(call) })
    CallLogFinder::SITUATIONS.each do |situation|
      expected = situations.select { |_, value| value == situation }.keys.map { |call| key(call) }
      expect(ids(situation: situation)).to match_array(expected)
    end
  end

  describe 'who sees what' do
    let!(:own_call) { whatsapp_call }
    let!(:other_call) { twilio_call(recording_sid: 'RE1') }
    let!(:orphan) { whatsapp_call(conversation: nil) }

    before { create(:inbox_member, inbox: whatsapp_inbox, user: agent) }

    it 'shows every call of the account to administrators, also without a conversation' do
      expect(ids).to contain_exactly(key(own_call), key(other_call), key(orphan))
    end

    it 'shows agents only calls of conversations they can open' do
      body = list(user: agent)

      expect(body['payload'].pluck('id')).to eq([key(own_call)])
      expect(body['meta']['totals']['total']).to eq(1)
      expect(body['options']['inboxes'].pluck('id')).to eq([whatsapp_inbox.id])
    end

    it 'does not leak calls of other inboxes through search or filters' do
      expect(ids(user: agent, q: 'João')).to be_empty
      expect(ids(user: agent, q: '933334444')).to be_empty
      expect(ids(user: agent, inbox_id: twilio_inbox.id)).to be_empty
      expect(ids(user: agent, recorded: true)).to be_empty
      expect(list(user: agent, inbox_id: twilio_inbox.id)['meta']['totals']['total']).to eq(0)
    end

    it 'never shows calls of another account' do
      other = create(:account)
      outsider = create(:user, account: other, role: :administrator)
      create(:account_user, account: other, user: agent, role: :administrator)

      get "/api/v1/accounts/#{other.id}/call_logs", params: { q: 'Maria' }, headers: outsider.create_new_auth_token
      expect(response.parsed_body['payload']).to be_empty

      # Administrator there, still an agent here.
      expect(ids(user: agent)).to eq([key(own_call)])
      get "/api/v1/accounts/#{other.id}/call_logs", headers: agent.create_new_auth_token
      expect(response.parsed_body['payload']).to be_empty
    end

    it 'includes conversations of the teams of the agent, and lets them play the recording' do
      team = create(:team, account: account)
      create(:team_member, team: team, user: agent)
      recording = "/api/v1/accounts/#{account.id}/twilio_voice_calls/#{other_call.id}/recording"
      allow(TwilioVoice::RecordingFetcher).to receive(:new).and_return(instance_double(TwilioVoice::RecordingFetcher, fetch: 'mp3'))

      get recording, headers: agent.create_new_auth_token
      expect(response).to have_http_status(:not_found)

      other_call.conversation.update!(team: team)
      expect(ids(user: agent)).to contain_exactly(key(own_call), key(other_call))
      get recording, headers: agent.create_new_auth_token
      expect(response).to have_http_status(:ok)
      expect(response.body).to eq('mp3')
    end
  end

  describe 'filters' do
    let!(:received) { whatsapp_call(created_at: 1.day.ago, agent: agent) }
    let!(:made) { twilio_call(created_at: 10.days.ago, direction: 'outbound', from_number: '+551140001000', to_number: '+5521933334444') }
    let!(:video) { video_call(created_at: 3.days.ago, contact: joao, created_by: admin) }

    it 'filters by kind, inbox, direction and agent' do
      expect(ids(source: 'video')).to eq([key(video)])
      expect(ids(inbox_id: whatsapp_inbox.id)).to eq([key(received)])
      expect(ids(direction: 'inbound')).to eq([key(received)])
      expect(ids(direction: 'outbound')).to eq([key(video), key(made)])
      expect(ids(agent_id: admin.id)).to eq([key(video)])
    end

    it 'filters by period and combines filters' do
      expect(ids(since: 5.days.ago.to_i)).to eq([key(received), key(video)])
      expect(ids(since: 5.days.ago.to_i, until: 2.days.ago.to_i)).to eq([key(video)])
      expect(ids(direction: 'outbound', source: 'twilio')).to eq([key(made)])
      expect(ids(situation: 'nothing')).to be_empty
    end

    it 'finds by contact name and by number, whatever the punctuation' do
      expect(ids(q: 'maria')).to eq([key(received)])
      expect(ids(q: 'lima')).to eq([key(video), key(made)])
      expect(ids(q: '(11) 91111-2222')).to eq([key(received)])
      expect(ids(q: '+55 21 93333')).to eq([key(video), key(made)])
      expect(ids(q: '100%')).to be_empty
      expect(ids(q: "' OR 1=1 --")).to be_empty
    end

    it 'finds the number that called even when it is not the one of the contact' do
      call = whatsapp_call(details: { 'from' => '5541977778888' })

      expect(ids(q: '41 97777-8888')).to eq([key(call)])
      expect(list(q: '41977778888')['payload'][0]['number']).to eq('+5541977778888')
    end

    it 'finds one call by its number in the account, whatever the kind' do
      expect(list['payload'].pluck('id', 'display_id')).to eq([received, video, made].map { |call| [key(call), call.display_id] })
      expect(ids(q: "##{video.display_id}")).to eq([key(video)])
      expect(ids(q: " # #{received.display_id} ")).to eq([key(received)])
      expect(ids(q: '#99999999999999999999')).to be_empty
    end

    it 'does not break with an absurd page' do
      expect(list(page: '99999999999999999999')['payload']).to be_empty
      expect(list(inbox_id: '99999999999999999999', agent_id: '99999999999999999999')['payload']).to be_empty
      expect(list(q: '#99999999999999999999')['payload']).to be_empty
    end

    it 'does not show an id of Meta as if it were a number' do
      whatsapp_call(details: { 'from' => 'BR.1234567890' })

      expect(list(direction: 'inbound')['payload'][0]['number']).to eq('+5511911112222')
    end

    it 'offers only the inboxes and agents that have calls' do
      create(:inbox, account: account)

      expect(list['options']['inboxes'].pluck('id')).to contain_exactly(whatsapp_inbox.id, twilio_inbox.id, web_inbox.id)
      expect(list['options']['agents']).to eq([{ 'id' => agent.id, 'name' => 'Ana' }, { 'id' => admin.id, 'name' => 'Bia' }])
    end

    it 'sorts by duration with the unknown ones last' do
      expect(ids(sort: '-duration')).to eq([key(made), key(received), key(video)])
      expect(ids(sort: 'duration')).to eq([key(received), key(made), key(video)])
      expect(ids(sort: 'created_at')).to eq([key(made), key(video), key(received)])
      expect(ids(sort: 'id; DROP TABLE users')).to eq([key(made), key(video), key(received)])
    end
  end

  describe 'missed calls without a return' do
    let(:missed) { { status: 'missed', answered_at: nil, duration_seconds: nil } }
    let!(:call) { whatsapp_call(created_at: 2.days.ago, **missed) }

    def unreturned(**)
      ids(situation: 'unreturned', **)
    end

    it 'finds only calls nobody answered, with the totals of the filter' do
      whatsapp_call(contact: joao, created_at: 1.day.ago)
      whatsapp_call(contact: joao, created_at: 1.day.ago, direction: 'outbound', **missed)

      expect(unreturned).to eq([key(call)])
      expect(list(situation: 'unreturned')['meta']['totals']).to include('total' => 1, 'missed' => 1)
      expect(unreturned(since: 1.day.ago.to_i)).to be_empty
    end

    it 'leaves out a customer somebody called back, even from another inbox and with no answer' do
      twilio_call(contact: maria, created_at: 1.day.ago, direction: 'outbound', from_number: '+551140001000',
                  to_number: maria.phone_number, **missed)

      expect(unreturned(since: 3.days.ago.to_i)).to be_empty
      expect(ids(situation: 'missed')).to eq([key(call)])
    end

    it 'leaves out a customer who called again and was answered' do
      whatsapp_call(created_at: 1.day.ago)

      expect(unreturned).to be_empty
    end

    it 'matches by number a call without the same contact' do
      unknown = twilio_call(contact: joao, created_at: 2.days.ago, **missed)
      unknown.update!(contact: nil, from_number: '+5541977778888')
      expect(unreturned).to contain_exactly(key(call), key(unknown))

      whatsapp_call(contact: create(:contact, account: account, phone_number: '+5541977778888'), created_at: 1.day.ago,
                    direction: 'outbound', details: { 'to' => '5541977778888' })
      expect(unreturned).to eq([key(call)])
    end

    it 'never takes two hidden numbers for the same person' do
      hidden = ['anonymous', '+266696687'].map do |number|
        missed_call = twilio_call(contact: create(:contact, account: account), created_at: 2.days.ago, from_number: number, **missed)
        twilio_call(contact: create(:contact, account: account), created_at: 1.day.ago, from_number: number)
        missed_call
      end

      expect(unreturned).to match_array([call, *hidden].map { |item| key(item) })
    end

    it 'still counts after a call made before it, another missed call or the calls of another customer' do
      whatsapp_call(created_at: 3.days.ago, direction: 'outbound')
      again = whatsapp_call(created_at: 1.day.ago, **missed)
      whatsapp_call(contact: joao, created_at: 1.day.ago, direction: 'outbound', details: { 'to' => '5521933334444' })

      expect(unreturned).to eq([key(again), key(call)])
    end

    it 'shows an agent only the calls they can open, knowing the return of a colleague' do
      other = twilio_call(created_at: 2.days.ago, **missed)
      create(:inbox_member, inbox: whatsapp_inbox, user: agent)
      expect(unreturned(user: agent)).to eq([key(call)])

      twilio_call(contact: maria, created_at: 1.day.ago, direction: 'outbound', to_number: maria.phone_number)
      expect(unreturned(user: agent)).to be_empty
      expect(unreturned).to eq([key(other)])
    end
  end

  it 'pages on the server, without repeating or skipping calls, and counts them all' do
    conversation = conversation_in(whatsapp_inbox, maria)
    stub_const('CallLogFinder::PER_PAGE', 2)
    calls = Array.new(5) { whatsapp_call(conversation: conversation, created_at: Time.zone.at(1_700_000_000)) }

    pages = (1..4).map { |page| list(page: page) }

    expect(pages.map { |body| body['payload'].size }).to eq([2, 2, 1, 0])
    expect(pages.flat_map { |body| body['payload'].pluck('id') }).to match_array(calls.map { |call| key(call) })
    expect(pages.last['meta']).to include('total_count' => 5, 'current_page' => 4, 'per_page' => 2)
    expect(pages.last['meta']['totals']).to include('total' => 5, 'answered' => 5, 'avg_duration' => 30)
  end

  it 'does not query more for more calls' do
    headers = admin.create_new_auth_token
    queries = lambda do
      count = 0
      counter = ->(*, payload) { count += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name]) || payload[:cached] }
      ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') do
        get "/api/v1/accounts/#{account.id}/call_logs", headers: headers
      end
      count
    end
    add = -> { [whatsapp_call(agent: agent), twilio_call(agent: agent), video_call(status: :ended)] }

    add.call
    queries.call
    few = queries.call
    4.times { add.call }

    expect(queries.call).to be <= few
    expect(response.parsed_body['payload'].size).to eq(15)
  end

  describe 'recording and transcript' do
    def capture_states(call)
      list['payload'].find { |row| row['id'] == key(call) }.values_at('recording', 'recording_parts', 'transcript')
    end

    it 'says why a WhatsApp call has nothing' do
      call = whatsapp_call

      expect(capture_states(call)).to eq(['off', 0, 'off'])

      whatsapp_channel.update_columns(provider_config: whatsapp_channel.provider_config.merge('record_voice_calls' => true)) # rubocop:disable Rails/SkipsModelValidations
      expect(capture_states(call)).to eq(['none', 0, 'off'])

      call.update!(ended_at: 1.minute.ago)
      expect(capture_states(call)).to eq(['pending', 0, 'off'])

      call.update!(details: { 'recording' => { 'status' => 'failed' }, 'transcript' => { 'status' => 'pending' } })
      expect(capture_states(call)).to eq(['failed', 0, 'pending'])

      call.update!(status: 'missed', answered_at: nil)
      expect(capture_states(call)).to eq([nil, 0, nil])
    end

    it 'goes by what was asked for in the call, not by the switch of today' do
      call = whatsapp_call(details: { 'captures_requested' => ['transcript'] })
      whatsapp_channel.update_columns(provider_config: whatsapp_channel.provider_config.merge('record_voice_calls' => true)) # rubocop:disable Rails/SkipsModelValidations

      expect(capture_states(call)).to eq(['off', 0, 'none'])
    end

    it 'offers the stored files, and finds the recorded calls' do
      recorded = whatsapp_call
      recorded.recording.attach(io: StringIO.new('ogg'), filename: 'call.ogg', content_type: 'audio/ogg')
      recorded.transcript.attach(io: StringIO.new('{}'), filename: 'call.json', content_type: 'application/json')
      recorded.update!(details: recorded.details.merge('recording' => { 'status' => 'ready' }, 'transcript' => { 'status' => 'ready' }))
      phone = twilio_call(recording_sid: 'RE2', details: { 'recording_sids' => %w[RE1 RE2] })
      whatsapp_call

      expect(capture_states(recorded)).to eq(['ready', 1, 'ready'])
      expect(capture_states(phone)).to eq(['ready', 2, 'unsupported'])
      expect(ids(recorded: true)).to contain_exactly(key(recorded), key(phone))
    end

    it 'never sends the identifiers of Meta or Twilio, or the link of a video call' do
      call = twilio_call(recording_sid: 'REsecret')
      video = video_call
      list

      expect(response.body).not_to include('REsecret')
      expect(response.body).not_to include(call.provider_call_id)
      expect(response.body).not_to include(video.token)
      expect(response.body).not_to include('api_key')
    end
  end

  # The panel of a phone call in "Ligações": a phone call never opens as a conversation.
  describe 'GET twilio_call' do
    let(:conversation) { conversation_in(twilio_inbox, joao) }
    let(:bot) { create(:agent_bot, account: account) }

    def panel(user: admin, status: :ok, **params)
      get "/api/v1/accounts/#{account.id}/call_logs/twilio_call", params: params, headers: user.create_new_auth_token
      expect(response).to have_http_status(status)
      response.parsed_body
    end

    def ai_note(call, content)
      create(:message, account: account, inbox: twilio_inbox, conversation: call.conversation, sender: bot, private: true,
                       message_type: :outgoing, content: content, source_id: "twilio_voice_ai_#{call.id}")
    end

    it 'gives the call, the log line and what the AI did, by the id of the call' do
      call = twilio_call(conversation: conversation, details: { 'ai' => { 'agent_name' => 'Sofia', 'started_at' => 1.hour.ago.to_i,
                                                                          'outcome' => 'ended', 'summary' => 'Quer o boleto [TESTE]' } })
      ai_note(call, "Atendimento da IA Sofia\n\n#{I18n.t('twilio_voice_calls.ai.summary')}: Quer o boleto [TESTE]\n\nCliente: Oi\nIA: Olá")

      body = panel(call_id: call.id)

      expect(body).to include('id' => key(call), 'call_id' => call.id, 'source' => 'twilio', 'situation' => 'answered',
                              'conversation_id' => conversation.display_id, 'log' => TwilioVoice::Notifier.new(call).log_text)
      expect(body['ai']).to eq('agent_name' => 'Sofia', 'outcome' => 'ended', 'summary' => 'Quer o boleto [TESTE]', 'message_taken' => false)
      expect(body['ai_transcript']).to eq("Cliente: Oi\nIA: Olá")
    end

    it 'finds the call of a conversation: the one of the message, else the latest' do
      first = twilio_call(conversation: conversation, created_at: 2.days.ago)
      latest = twilio_call(conversation: conversation)
      first.update!(message: create(:message, account: account, inbox: twilio_inbox, conversation: conversation, message_type: :activity))

      expect(panel(conversation_id: conversation.display_id)['call_id']).to eq(latest.id)
      expect(panel(conversation_id: conversation.display_id, message_id: first.message_id)['call_id']).to eq(first.id)
      expect(panel(conversation_id: conversation.display_id, message_id: 0)['call_id']).to eq(latest.id)
    end

    it 'has no AI part for a call the AI did not take' do
      body = panel(call_id: twilio_call.id)

      expect(body['ai']).to be_nil
      expect(body['ai_transcript']).to be_nil
    end

    it 'shows the call only to who sees it in the list' do
      call = twilio_call(conversation: conversation)

      panel(user: agent, status: :not_found, call_id: call.id)
      panel(user: agent, status: :not_found, conversation_id: conversation.display_id)

      create(:inbox_member, inbox: twilio_inbox, user: agent)
      expect(panel(user: agent, call_id: call.id)['call_id']).to eq(call.id)
    end

    it 'leaves out the transcript for who cannot hear recordings' do
      call = twilio_call(conversation: conversation, details: { 'ai' => { 'started_at' => 1.hour.ago.to_i, 'summary' => 'Resumo [TESTE]' } })
      ai_note(call, "Atendimento da IA\n\nCliente: Oi")
      create(:inbox_member, inbox: twilio_inbox, user: agent)
      role = create(:custom_role, account: account, permissions: %w[conversation_manage call_view])
      agent.account_users.find_by(account: account).update!(custom_role: role)

      body = panel(user: agent, call_id: call.id)

      expect(body['ai']['summary']).to eq('Resumo [TESTE]')
      expect(body['ai_transcript']).to be_nil
    end

    it 'is a 404 for a call of another account or a conversation that is not a phone call' do
      other = create(:twilio_voice_call)

      bodies = [{ call_id: other.id }, { conversation_id: conversation_in(web_inbox, maria).display_id }, {}].map do |params|
        panel(status: :not_found, **params)
      end
      expect(bodies).to all(include('error'))
    end
  end
end
