require 'rails_helper'

# The scenarios of the request, through the real entry points: Meta's webhooks in, send services out.
# Only made up data and no request to Meta.
describe Whatsapp::ServiceWindow do
  let(:now) { Time.zone.parse('2026-12-18 15:00:00') }
  let(:customer) { '5511999990000' }
  let(:channel) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).tap do |ch|
      ch.update!(provider_config: ch.provider_config.merge('receive_voice_calls' => true, 'make_voice_calls' => true))
    end
  end
  let(:inbox) { channel.inbox }
  let(:account) { channel.account }
  let(:conversation) { inbox.conversations.last }
  let(:window) { WhatsappServiceWindow.last }
  let(:events) { WhatsappServiceWindowEvent }

  before do
    release_message_locks
    travel_to(now)
  end

  after do
    release_message_locks
    GlobalConfig.clear_cache
  end

  # By their exact id: a search of the keys in Redis (SCAN) can leave one behind, and the next example loses its message.
  def release_message_locks
    (0..3).each { |number| Whatsapp::MessageDedupLock.new("wamid.#{number}").release! }
  end

  def configure(values)
    InstallationConfig.find_or_initialize_by(name: Whatsapp::ServiceWindow::Settings::CONFIG_NAME).update!(value: values, locked: true)
  end

  def webhook(field, value)
    { object: 'whatsapp_business_account', entry: [{ id: 'WABA', changes: [{ field: field, value: value }] }] }.with_indifferent_access
  end

  def customer_sends(id, at: Time.current, **extra)
    message = { id: id, from: customer, type: 'text', text: { body: 'Oi' }, timestamp: at&.to_i&.to_s }.compact.merge(extra)
    value = { contacts: [{ profile: { name: 'Maria' }, wa_id: customer }], messages: [message] }
    Whatsapp::IncomingMessageWhatsappCloudService.new(inbox: inbox, params: webhook('messages', value)).perform
  end

  def company_sends(**attributes)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, content: 'Olá', **attributes)
  end

  def status_arrives(message, **extra)
    status = { id: message.source_id, status: 'sent', timestamp: Time.current.to_i.to_s, recipient_id: customer }.merge(extra)
    Whatsapp::IncomingMessageWhatsappCloudService.new(inbox: inbox, params: webhook('messages', { statuses: [status] })).perform
  end

  def call_arrives(id, **extra)
    call = { id: id, from: customer, event: 'connect', direction: 'USER_INITIATED', timestamp: Time.current.to_i.to_s,
             session: { sdp_type: 'offer', sdp: 'v=0' } }.merge(extra)
    value = { contacts: [{ profile: { name: 'Maria' }, wa_id: customer }], calls: [call] }
    Whatsapp::VoiceCalls::WebhookService.new(inbox: inbox, params: webhook('calls', value)).perform
  end

  def company_calls(**attributes)
    WhatsappVoiceCall.create!(account: account, inbox: inbox, contact: conversation.contact, conversation: conversation, direction: 'outbound',
                              status: 'dialing', provider_call_id: SecureRandom.hex, **attributes)
  end

  def can_reply?
    Conversation.find(conversation.id).can_reply?
  end

  describe 'messages' do
    it '1. opens the window when the customer sends a message, counting from the time Meta gives' do
      customer_sends('wamid.1', at: 2.hours.ago)

      expect(can_reply?).to be(true)
      expect(window).to have_attributes(last_customer_window_activity_at: 2.hours.ago, last_activity_type: 'customer_message')
      expect(Whatsapp::ServiceWindow::State.new(conversation).expires_at).to eq(22.hours.from_now)
      expect(events.last).to have_attributes(event_type: 'customer_message', effect: 'opened', reason: 'rule_customer_message')
    end

    it '2. starts again at each message of the customer' do
      customer_sends('wamid.1', at: 20.hours.ago)
      customer_sends('wamid.2')

      expect(Whatsapp::ServiceWindow::State.new(conversation).expires_at).to eq(24.hours.from_now)
      expect(events.count).to eq(1)
    end

    it '3 to 5. does not move with an agent message, an automation message or a template' do
      customer_sends('wamid.1', at: 23.hours.ago)

      company_sends
      company_sends(content_attributes: { automation_rule_id: 1 })
      company_sends(message_type: :template, additional_attributes: { template_params: { name: 'ola' } })

      expect(window.reload.last_customer_window_activity_at).to eq(23.hours.ago)
      travel_to(now + 61.minutes) { expect(can_reply?).to be(false) }
    end

    it 'does not move with a reaction or with the copy of a message sent by the phone app' do
      customer_sends('wamid.1', at: 5.hours.ago)
      customer_sends('wamid.2', type: 'reaction', reaction: { emoji: '👍', message_id: 'wamid.1' })
      echo = webhook('smb_message_echoes', { message_echoes: [{ id: 'wamid.3', to: customer, type: 'text', text: { body: 'Oi' },
                                                                timestamp: Time.current.to_i.to_s }] })
      Whatsapp::IncomingMessageWhatsappCloudService.new(inbox: inbox, params: echo, outgoing_echo: true).perform

      expect(window.reload.last_customer_window_activity_at).to eq(5.hours.ago)
    end

    it '17. counts a message that comes twice only once' do
      2.times { customer_sends('wamid.1', at: 3.hours.ago) }

      expect(conversation.messages.incoming.count).to eq(1)
      expect(events.count).to eq(1)
    end

    it '18. keeps the newest activity when an older message arrives later' do
      customer_sends('wamid.2', at: 1.hour.ago)
      customer_sends('wamid.1', at: 6.hours.ago)

      expect(window.reload.last_customer_window_activity_at).to eq(1.hour.ago)
    end

    it '19. changes nothing when the same event is processed again' do
      customer_sends('wamid.1', at: 3.hours.ago)
      message = conversation.messages.incoming.last
      recorder = Whatsapp::ServiceWindow::Recorder.new(conversation)

      expect { recorder.customer_message(key: 'wamid.1', occurred_at: 3.hours.ago, message: message) }
        .not_to(change { [window.reload.attributes, events.count] })
    end

    it '20. gives the same result in any time zone' do
      Time.use_zone('America/Sao_Paulo') { customer_sends('wamid.1', at: 23.hours.ago) }

      Time.use_zone('Asia/Tokyo') { expect(can_reply?).to be(true) }
      travel_to(now + 1.hour)
      Time.use_zone('America/Sao_Paulo') { expect(can_reply?).to be(false) }
    end

    it 'does not open past 24 hours with a clock ahead of ours' do
      customer_sends('wamid.1', at: 3.hours.from_now)

      expect(window.last_customer_window_activity_at).to eq(now)
    end

    it 'does not lose the message when the window cannot be recorded' do
      allow(WhatsappServiceWindow).to receive(:find_or_create_by!).and_raise(ActiveRecord::StatementInvalid)

      customer_sends('wamid.1')

      expect(conversation.messages.incoming.count).to eq(1)
      expect(can_reply?).to be(true)
    end
  end

  describe 'sending' do
    let!(:provider) { instance_double(Whatsapp::Providers::WhatsappCloudService, send_message: 'wamid.out', send_template: 'wamid.tpl') }

    before do
      allow(Whatsapp::Providers::WhatsappCloudService).to receive(:new).and_return(provider)
      customer_sends('wamid.1', at: 23.hours.ago)
    end

    def deliver(message)
      Whatsapp::SendOnWhatsappService.new(message: Message.find(message.id)).perform
      message.reload
    end

    it '7. sends a free message while the window is open' do
      expect(deliver(company_sends).source_id).to eq('wamid.out')
    end

    it '6 and 22. blocks a free message after the window closes, whatever the screen allowed' do
      message = company_sends
      travel_to(now + 61.minutes)

      expect(deliver(message)).to have_attributes(status: 'failed',
                                                  external_error: I18n.t('errors.whatsapp.message_outside_messaging_window'))
      expect(provider).not_to have_received(:send_message)
    end

    it '8. sends an approved template after the window closes and keeps it closed' do
      channel.update!(message_templates: [{ 'name' => 'ola', 'status' => 'approved', 'language' => 'pt_BR', 'namespace' => 'x',
                                            'components' => [{ 'type' => 'BODY', 'text' => 'Olá' }] }])
      travel_to(now + 61.minutes)
      message = company_sends(additional_attributes: { template_params: { name: 'ola', language: 'pt_BR', namespace: 'x', processed_params: {} } })

      expect(deliver(message).source_id).to eq('wamid.tpl')
      expect(can_reply?).to be(false)
    end
  end

  describe 'ads' do
    let(:ad) { { referral: { source_type: 'ad', source_id: '120', ctwa_clid: 'clid' } } }
    let(:state) { Whatsapp::ServiceWindow::State.new(Conversation.find(conversation.id)) }

    it '9. ignores the click of an ad without a message' do
      customer_sends('wamid.1', type: 'request_welcome', **ad)

      expect(WhatsappServiceWindow.count).to eq(0)
    end

    it '10 and 12. shows the special window only after Meta confirms it, until the time Meta gives' do
      customer_sends('wamid.1', **ad)
      expect(state.free_entry_point_status).to eq('waiting')
      expect(events.find_by(event_type: 'ad_interaction')).to have_attributes(effect: 'none', details: { 'ad_id' => '120', 'source_type' => 'ad' })

      travel_to(now + 1.hour)
      answer = company_sends(source_id: 'wamid.out')
      status_arrives(answer, pricing: { type: 'free_entry_point', category: 'referral_conversion' },
                             conversation: { id: 'fep1', expiration_timestamp: (now + 73.hours).to_i.to_s })
      status_arrives(answer, status: 'delivered', pricing: { type: 'free_entry_point' }, conversation: { id: 'fep1' })

      fep = Whatsapp::ServiceWindow::State.new(Conversation.find(conversation.id)).payload[:free_entry_point]
      expect(fep).to eq(status: 'active', started_at: (now + 1.hour).to_i, expires_at: (now + 73.hours).to_i, expiry_from_meta: true)
      expect(events.where(event_type: 'free_entry_point').count).to eq(1)
    end

    it '12. uses the duration of the settings while Meta does not give the time, and corrects it when it does' do
      customer_sends('wamid.1', **ad)
      answer = company_sends(source_id: 'wamid.out')

      status_arrives(answer, status: 'delivered', pricing: { type: 'free_entry_point' }, conversation: { id: 'fep1' })
      expect(window.reload).to have_attributes(free_entry_point_expires_at: 72.hours.from_now, free_entry_point_expiry_from_meta: false)

      status_arrives(answer, pricing: { type: 'free_entry_point' }, conversation: { id: 'fep1', expiration_timestamp: 48.hours.from_now.to_i.to_s })
      expect(window.reload).to have_attributes(free_entry_point_expires_at: 48.hours.from_now, free_entry_point_expiry_from_meta: true)
    end

    it 'never allows a free message by the special window alone' do
      customer_sends('wamid.1', **ad)
      status_arrives(company_sends(source_id: 'wamid.out'), pricing: { type: 'free_entry_point' }, conversation: { id: 'fep1' })
      travel_to(now + 25.hours)

      expect(state.free_entry_point_status).to eq('active')
      expect(can_reply?).to be(false)
    end

    it '11. does not apply the special window to an ad that Meta did not confirm, nor to a normal message' do
      customer_sends('wamid.1', **ad)
      status_arrives(company_sends(source_id: 'wamid.out'), pricing: { type: 'free_customer_service', category: 'service' })
      expect(window.reload.free_entry_point_started_at).to be_nil

      travel_to(now + 24.hours)
      expect(Whatsapp::ServiceWindow::State.new(Conversation.find(conversation.id)).free_entry_point_status).to eq('none')
    end
  end

  # Meta's calling page confirms three cases: the customer calls (answered or not) and the customer answers our call.
  describe 'calls' do
    it '13. opens with a call of the customer that was answered, from the time of the call' do
      call_arrives('wacid.1', timestamp: 5.minutes.ago.to_i.to_s)
      WhatsappVoiceCall.last.update!(status: 'in_progress', answered_at: 4.minutes.ago)

      expect(can_reply?).to be(true)
      expect(window.reload).to have_attributes(last_customer_window_activity_at: 5.minutes.ago, last_activity_type: 'inbound_call_answered')
      expect(events.last).to have_attributes(event_type: 'inbound_call_answered', direction: 'inbound', status: 'in_progress', effect: 'opened',
                                             reason: 'rule_inbound_call_answered')
    end

    it '14. opens with a call of the customer that nobody answered' do
      call_arrives('wacid.1')
      call_arrives('wacid.1', event: 'terminate')

      expect(can_reply?).to be(true)
      expect(events.last).to have_attributes(event_type: 'inbound_call_unanswered', status: 'missed', effect: 'opened')
    end

    it '13 and 14. waits for the end of the call when the settings treat the two cases differently' do
      configure('events' => { 'inbound_call_unanswered' => { 'opens' => false, 'renews' => false } })

      call_arrives('wacid.1')
      expect(events.last).to have_attributes(effect: 'none', reason: 'waiting_call')
      call_arrives('wacid.1', event: 'terminate')

      expect(events.last).to have_attributes(status: 'missed', effect: 'none', reason: 'off_in_settings')
      expect(can_reply?).to be(false)
    end

    context 'when the company calls' do
      before do
        customer_sends('wamid.1', at: 2.days.ago)
        GlobalConfig.clear_cache
      end

      it '15. opens when the customer answers' do
        company_calls.update!(status: 'in_progress', answered_at: Time.current)

        expect(can_reply?).to be(true)
        expect(events.calls.last).to have_attributes(event_type: 'outbound_call_answered', direction: 'outbound', effect: 'opened')
      end

      it '15. does not open when the customer does not answer: no page of Meta confirms it' do
        configure('events' => { 'outbound_call_unanswered' => { 'opens' => true, 'renews' => true } })
        company_calls.update!(status: 'missed', ended_at: Time.current)

        expect(can_reply?).to be(false)
        expect(events.calls.last).to have_attributes(event_type: 'outbound_call_unanswered', effect: 'none', reason: 'blocked_not_confirmed')
      end
    end

    it '16. keeps one event for each call, with its direction, status and time' do
      call_arrives('wacid.1')
      2.times { call_arrives('wacid.1', event: 'terminate') }
      call_arrives('wacid.2')

      expect(events.calls.pluck(:direction, :status, :occurred_at)).to contain_exactly(['inbound', 'missed', now], ['inbound', 'ringing', now])
    end

    it 'stays still when the Super Admin turns the call events off' do
      configure('call_events_enabled' => false)
      call_arrives('wacid.1')

      expect(WhatsappVoiceCall.count).to eq(1)
      expect(events.count).to eq(0)
      expect(can_reply?).to be(false)
    end
  end

  describe 'settings' do
    it '21. follows a change of the Super Admin at once, also in open windows' do
      customer_sends('wamid.1', at: 10.hours.ago)
      expect(can_reply?).to be(true)

      configure('standard_hours' => 8)
      expect(can_reply?).to be(false)
    end

    it 'goes back to the time of the last message here when the automatic control is off' do
      customer_sends('wamid.1', at: 23.hours.ago)
      configure('automatic_control' => false, 'standard_hours' => 8)

      travel_to(now + 23.hours) { expect(can_reply?).to be(true) }
      travel_to(now + 24.hours) { expect(can_reply?).to be(false) }
    end

    it 'ignores an event without time when the Super Admin chose so' do
      customer_sends('wamid.1', at: 5.hours.ago)
      configure('missing_time' => 'ignore_event')
      customer_sends('wamid.2', at: nil)

      expect(window.reload.last_customer_window_activity_at).to eq(5.hours.ago)
    end
  end

  describe 'conversations from before this record' do
    it 'keeps the previous calculation and does not close the window with a late webhook' do
      customer_sends('wamid.1')
      WhatsappServiceWindow.delete_all
      expect(can_reply?).to be(true)

      customer_sends('wamid.0', at: 30.hours.ago)
      expect(can_reply?).to be(true)
    end

    it 'does not reopen a closed window with a message that arrives late' do
      travel_to(now - 30.hours) { customer_sends('wamid.1') }
      WhatsappServiceWindow.delete_all

      customer_sends('wamid.0', at: 31.hours.ago)
      expect(can_reply?).to be(false)
    end

    context 'with two conversations of the same contact' do
      let(:old_conversation) { inbox.conversations.first }
      let(:new_conversation) { inbox.conversations.last }

      def can_reply_in?(conversation)
        Conversation.find(conversation.id).can_reply?
      end

      before do
        travel_to(now - 5.days) { customer_sends('wamid.1') }
        travel_to(now - 2.hours) do
          other = create(:conversation, account: account, inbox: inbox, contact: old_conversation.contact,
                                        contact_inbox: old_conversation.contact_inbox)
          create(:message, account: account, inbox: inbox, conversation: other, message_type: :incoming, content: 'Oi')
        end
        WhatsappServiceWindow.delete_all
      end

      it 'changes nothing with an event that does not move the window' do
        expect { company_calls(conversation: old_conversation, status: 'missed', ended_at: Time.current) }
          .not_to(change { [can_reply_in?(old_conversation), can_reply_in?(new_conversation)] }.from([false, true]))

        expect(window.last_customer_window_activity_at).to be_nil
      end

      it 'renews from the last message of any conversation' do
        configure('events' => { 'outbound_call_answered' => { 'opens' => false, 'renews' => true } })
        company_calls(conversation: old_conversation, status: 'in_progress', answered_at: Time.current)

        expect(events.calls.last).to have_attributes(effect: 'renewed', reason: 'rule_outbound_call_answered')
        expect(can_reply_in?(new_conversation)).to be(true)
      end
    end
  end

  it 'tells the screens of the inbox, without starting automations' do
    agent = create(:user, account: account, role: :agent)
    create(:inbox_member, inbox: inbox, user: agent)

    expect { customer_sends('wamid.1') }.to have_enqueued_job(ActionCableBroadcastJob).with(
      [agent.pubsub_token], 'conversation.messaging_window_updated',
      hash_including(can_reply: true, conversation_ids: [1], messaging_window: hash_including(status: 'open', expires_at: 24.hours.from_now.to_i))
    )
  end
end
