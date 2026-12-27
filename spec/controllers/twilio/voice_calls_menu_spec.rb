require 'rails_helper'

# "Menu de atendimento" (URA) of a received call. Twilio is never called: webhooks are signed locally with the inbox
# auth token, like Twilio does.
RSpec.describe 'Twilio::VoiceCallsController menu', type: :request do
  include_context 'with Twilio voice encryption'

  let(:account) { create(:account) }
  let(:channel) { create(:channel_twilio_voice, account: account, phone_number: '+551140002000') }
  let(:inbox) { channel.inbox }
  let(:agent) { create(:user, account: account, role: :agent, name: 'Ana') }
  let(:sales_agent) { create(:user, account: account, role: :agent, name: 'Bruno') }
  let(:outsider) { create(:user, account: account, role: :agent, name: 'Carla') }
  let(:team) { create(:team, account: account, name: 'Vendas') }
  let(:customer_number) { '+5511987650000' }
  let(:incoming) { { 'CallSid' => 'CA0900', 'From' => customer_number, 'To' => channel.phone_number, 'CallStatus' => 'ringing' } }
  let(:submenu) do
    create(:twilio_voice_menu, account: account, name: 'Vendas', greeting: 'Novos clientes, tecle 1.',
                               options: [{ digit: '1', label: 'Novos', action: 'agent', target_id: sales_agent.id }])
  end
  let(:menu) do
    create(:twilio_voice_menu, account: account, name: 'Principal', greeting: 'Para vendas tecle 1 & suporte 2 <já>.',
                               max_attempts: 2,
                               options: [
                                 { digit: '1', label: 'Vendas', action: 'team', target_id: team.id },
                                 { digit: '2', label: 'Suporte', action: 'inbox' },
                                 { digit: '3', label: 'Endereço', action: 'message', message: 'Rua A, 10.' },
                                 { digit: '4', label: 'Mais', action: 'menu', target_id: submenu.id },
                                 { digit: '5', label: 'IA', action: 'ai' },
                                 { digit: '9', label: 'Repetir', action: 'repeat' }
                               ])
  end

  before do
    [agent, sales_agent].each { |user| create(:inbox_member, inbox: inbox, user: user) }
    create(:team_member, team: team, user: sales_agent)
    create(:team_member, team: team, user: outsider)
    channel.update!(menu_settings: { menu_id: menu.id })
  end

  def twilio_post(path, params)
    params = params.merge('AccountSid' => channel.account_sid)
    signature = Twilio::Security::RequestValidator.new(channel.auth_token).build_signature_for("http://www.example.com#{path}", params)
    post path, params: params, headers: { 'X-Twilio-Signature' => signature }
  end

  def incoming_path
    "/twilio/voice/#{channel.webhook_token}/incoming"
  end

  def menu_path(call, menu_id, step)
    "/twilio/voice/#{channel.webhook_token}/menu?#{URI.encode_www_form(call_id: call.id, menu_id: menu_id, step: step)}"
  end

  def press(digits, menu_id: menu.id, step: 1)
    params = { 'CallSid' => 'CA0900' }
    params['Digits'] = digits if digits
    twilio_post(menu_path(call, menu_id, step), params)
  end

  def call
    TwilioVoiceCall.find_by!(provider_call_id: 'CA0900')
  end

  def answer_call
    twilio_post(incoming_path, incoming)
  end

  describe 'answering' do
    it 'plays the greeting in a one-key gather, escaped, before ringing anybody' do
      expect { answer_call }.not_to have_enqueued_job(TwilioVoice::RingTimeoutJob)

      expect(response.body).to include('<Gather', 'input="dtmf"', 'numDigits="1"', 'timeout="5"', 'actionOnEmptyResult="true"',
                                       'Para vendas tecle 1 &amp; suporte 2 &lt;já&gt;.', '<Redirect')
      expect(response.body).to include("menu?call_id=#{call.id}&amp;menu_id=#{menu.id}&amp;step=1")
      expect(response.body).not_to include('<Conference')
      expect(call).to have_attributes(status: 'in_progress', agent_id: nil)
      expect(call.details['menu']).to include('state' => 'choosing', 'step' => 1, 'menu_name' => 'Principal')
      expect(call.message.content).to eq("Incoming call from #{customer_number}: in the call menu")
    end

    it 'gives the same greeting when Twilio retries the incoming webhook' do
      answer_call
      first = response.body
      answer_call

      expect(response.body).to eq(first)
      expect(TwilioVoiceCall.where(provider_call_id: 'CA0900').count).to eq(1)
    end

    it 'keeps the call as before when the menu is off' do
      channel.update!(menu_settings: { menu_id: nil })
      answer_call

      expect(response.body).to include('<Conference')
      expect(call.status).to eq('ringing')
    end

    it 'skips the menu for a contact in the blacklist' do
      contact = create(:contact, account: account, phone_number: customer_number)
      ContactBlacklist.add!(contact, reason: '[TESTE]')
      answer_call

      expect(response.body).to include('<Conference')
      expect(call.details['menu']).to be_nil
    end

    it 'falls back to ringing the inbox when the menu was deleted' do
      channel.update_columns(menu_settings: channel.menu_settings.merge('menu_id' => menu.id + 1000)) # rubocop:disable Rails/SkipsModelValidations
      answer_call

      expect(response.body).to include('<Conference')
    end

    it 'rejects a menu webhook without a valid Twilio signature' do
      answer_call
      post menu_path(call, menu.id, 1), params: { 'CallSid' => 'CA0900', 'Digits' => '2' }, headers: { 'X-Twilio-Signature' => 'bad' }

      expect(response).not_to have_http_status(:ok)
      expect(call.details['menu']['state']).to eq('choosing')
    end
  end

  describe 'keys' do
    before { answer_call }

    it 'rings only the team members who have the inbox and moves the conversation to the team' do
      expect { press('1') }.to have_enqueued_job(ActionCableBroadcastJob)
        .with([sales_agent.pubsub_token], 'twilio_voice_call.ringing', anything)
        .and have_enqueued_job(TwilioVoice::RingTimeoutJob)

      expect(response.body).to include('<Conference', call.conference_name)
      expect(call).to have_attributes(status: 'ringing', ring_user_ids: [sales_agent.id])
      expect(call.conversation.reload.team).to eq(team)
      expect(call.message.reload.content).to eq("Incoming call from #{customer_number}: ringing · chose 1 · Vendas")
      expect(call.push_payload[:menu_choice]).to eq('1 · Vendas')
    end

    it 'rings every agent of the inbox for an inbox key' do
      expect { press('2') }.to have_enqueued_job(ActionCableBroadcastJob)
        .with(array_including(agent.pubsub_token, sales_agent.pubsub_token), 'twilio_voice_call.ringing', anything)

      expect(call.ring_user_ids).to be_nil
    end

    it 'says the message and hangs up, counting the call as answered by the menu' do
      press('3')

      expect(response.body).to include('Rua A, 10.', '<Hangup')
      expect(call.answered_at).to be_present
      expect(call.details['menu']).to include('state' => 'ended', 'outcome' => 'message')
    end

    it 'opens a submenu and follows its key' do
      press('4')
      expect(response.body).to include('Novos clientes, tecle 1.', "menu_id=#{submenu.id}&amp;step=2")

      press('1', menu_id: submenu.id, step: 2)
      expect(call).to have_attributes(status: 'ringing', ring_user_ids: [sales_agent.id])
      expect(call.menu_choice_text).to eq('4 · Mais › 1 · Novos')
    end

    it 'repeats the menu' do
      press('9')

      expect(response.body).to include('Para vendas', 'step=2')
      expect(call.details['menu']['state']).to eq('choosing')
    end

    it 'says "invalid option" and plays the menu again, then follows the fallback' do
      press('7')
      expect(response.body).to include('Invalid option.', 'step=2')

      press(nil, step: 2)
      expect(response.body).to include('<Conference')
      expect(call.details['menu']).to include('state' => 'routed', 'fallback_reason' => 'no_input')
    end

    it 'answers a retried step with the same TwiML and does not ring twice' do
      press('1')
      first = response.body

      expect { press('1') }.not_to have_enqueued_job(TwilioVoice::RingTimeoutJob)
      expect(response.body).to eq(first)
    end

    it 'ignores an old step' do
      press('9')
      expect { press('1', step: 1) }.not_to have_enqueued_job(TwilioVoice::RingTimeoutJob)
      expect(call.details['menu']['state']).to eq('choosing')
    end

    it 'rings the inbox when the team of the key was deleted' do
      team.destroy!
      press('1')

      expect(call).to have_attributes(status: 'ringing', ring_user_ids: nil)
      expect(call.details['menu']['fallback_reason']).to eq('team_missing')
    end

    it 'rings the inbox when nobody of the team has the inbox' do
      InboxMember.where(user: sales_agent).destroy_all
      press('1')

      expect(call.ring_user_ids).to be_nil
      expect(call.details['menu']['fallback_reason']).to eq('team_unreachable')
    end

    it 'rings the inbox when the AI is not ready' do
      press('5')

      expect(response.body).to include('<Conference')
      expect(call.details['menu']['fallback_reason']).to eq('ai_unavailable')
    end

    it 'ends in the missed-call notice when the customer hangs up in the menu' do
      expect do
        twilio_post("/twilio/voice/#{channel.webhook_token}/status?call_id=#{call.id}",
                    'CallSid' => 'CA0900', 'CallStatus' => 'completed', 'CallDuration' => '12')
      end.to have_enqueued_job(TwilioVoice::MissedCallNoticeJob)

      expect(call.status).to eq('missed')
    end
  end

  describe 'submenus in a circle' do
    it 'stops after the step limit and rings the inbox' do
      looping = create(:twilio_voice_menu, account: account, name: 'Loop', greeting: 'Tecle 1.',
                                           options: [{ digit: '1', label: 'Volta', action: 'repeat' }])
      channel.update!(menu_settings: { menu_id: looping.id })
      answer_call

      1.upto(TwilioVoice::MenuFlow::MAX_STEPS) { |step| press('1', menu_id: looping.id, step: step) }

      expect(response.body).to include('<Conference')
      expect(call.details['menu']['fallback_reason']).to eq('too_many_steps')
    end
  end

  describe 'AI key' do
    let(:ai_agent) { create(:crm_ai_agent, account: account, name: 'Sofia') }

    around { |example| with_modified_env(FRONTEND_URL: 'https://chat.example.com') { example.run } }

    before do
      create(:crm_ai_setting, :active, account: account)
      CrmAiAgentInbox.create!(crm_ai_agent: ai_agent, inbox: inbox)
      allow(Crm::Ai::AccountProvider).to receive(:key_for).and_return(instance_double(CrmAiProviderKey, api_key: 'fixture-openai-key',
                                                                                                        api_base_url: nil))
    end

    it 'answers with the menu first and passes the call to the AI only through the key' do
      answer_call
      expect(response.body).to include('<Gather')
      expect(response.body).not_to include('<Connect')

      press('5')
      expect(response.body).to include('<Connect', "ai_done?call_id=#{call.id}")
      expect(call.details['ai']).to include('state' => 'answering', 'agent_name' => 'Sofia')
      expect(call.details['menu']['routed_to']).to eq('ai')
    end

    it 'rings the team instead of the AI when the AI is blocked for the contact' do
      answer_call
      CrmContactAiBlock.create!(account: account, contact_id: call.contact_id)

      press('5')

      expect(response.body).to include('<Conference')
      expect(response.body).not_to include('<Connect')
      expect(call.status).to eq('ringing')
      expect(call.details['menu']['fallback_reason']).to eq('contact_ai_blocked')
      expect(call.details['ai']).to be_nil
    end
  end

  describe 'outside the working hours' do
    before do
      inbox.update!(working_hours_enabled: true)
      inbox.working_hours.update_all(closed_all_day: true, open_all_day: false) # rubocop:disable Rails/SkipsModelValidations
    end

    it 'says the after-hours message, hangs up and leaves a missed call' do
      channel.update!(menu_settings: { after_hours: 'message', after_hours_message: 'Voltamos às 8h.' })
      answer_call

      expect(response.body).to include('Voltamos às 8h.', '<Hangup')
      expect(response.body).not_to include('<Gather')

      twilio_post("/twilio/voice/#{channel.webhook_token}/status?call_id=#{call.id}",
                  'CallSid' => 'CA0900', 'CallStatus' => 'completed', 'CallDuration' => '5')
      expect(call.status).to eq('missed')
      expect(call.message.reload.content).to eq("Missed call from #{customer_number} · after hours")
    end

    it 'plays the after-hours menu' do
      night = create(:twilio_voice_menu, account: account, name: 'Noite', greeting: 'Estamos fechados.',
                                         options: [{ digit: '1', label: 'Recado', action: 'inbox' }])
      channel.update!(menu_settings: { after_hours: 'menu', after_hours_menu_id: night.id })
      answer_call

      expect(response.body).to include('Estamos fechados.', "menu_id=#{night.id}")
    end
  end
end
