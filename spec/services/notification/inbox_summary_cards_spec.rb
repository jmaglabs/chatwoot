require 'rails_helper'

RSpec.describe Notification::InboxSummaryCards do
  include_context 'with Twilio voice encryption'

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:own_inbox) { create(:inbox, account: account) }
  let(:own_conversation) { create(:conversation, account: account, inbox: own_inbox) }
  let(:other_conversation) { create(:conversation, account: account) }
  let(:zone) { ActiveSupport::TimeZone['America/Sao_Paulo'] }

  before { create(:inbox_member, inbox: own_inbox, user: agent) }

  def cards(user = admin)
    described_class.new(User.find(user.id), Account.find(account.id), zone).perform
  end

  it 'has no card in an account without WhatsApp, calls and AI agents' do
    expect(cards).to eq(whatsapp_window: nil, missed_calls: nil, ai_alerts: nil, ai_failures: nil)
  end

  describe 'WhatsApp windows about to close' do
    let(:whatsapp) do
      create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox
    end

    after { GlobalConfig.clear_cache }

    def talk(message_at, **attributes)
      create(:conversation, account: account, inbox: whatsapp, **attributes).tap do |conversation|
        create(:message, account: account, inbox: whatsapp, conversation: conversation, message_type: :incoming, created_at: message_at)
      end
    end

    it 'counts the open conversations the person can open' do
      talk(23.5.hours.ago)
      talk(23.5.hours.ago, assignee: admin)
      talk(23.5.hours.ago).resolved!
      talk(2.hours.ago)

      expect(cards[:whatsapp_window]).to eq(2)
      expect(cards(agent)[:whatsapp_window]).to be_nil

      create(:inbox_member, inbox: whatsapp, user: agent)
      expect(cards(agent)[:whatsapp_window]).to eq(2)
    end

    it 'shows the same number as the list it opens' do
      talk(23.5.hours.ago)
      Current.account = account
      list = ConversationFinder.new(admin, { status: 'open', assignee_type: 'all', conversation_type: 'whatsapp_window' }).perform

      expect(cards[:whatsapp_window]).to eq(1)
      expect(list[:count][:all_count]).to eq(1)
    end

    it 'is zero without a window about to close, and has no card when the window is hidden in the Super Admin' do
      whatsapp
      expect(cards[:whatsapp_window]).to eq(0)

      InstallationConfig.find_or_initialize_by(name: Whatsapp::ServiceWindow::Settings::CONFIG_NAME)
                        .update!(value: { 'show_window_info' => false }, locked: true)
      GlobalConfig.clear_cache
      expect(cards[:whatsapp_window]).to be_nil
    end
  end

  describe 'AI alerts' do
    before do
      create(:crm_ai_agent, account: account)
      create(:crm_ai_handoff, account: account, conversation: own_conversation)
      create(:crm_ai_handoff, account: account, conversation: other_conversation)
      create(:crm_ai_handoff, account: account, conversation: own_conversation, status: 'acknowledged')
      SupportCase.create!(conversation: own_conversation, title: 'Caso fictício', details: 'Detalhe')
      SupportCase.create!(conversation: other_conversation, title: 'Caso fictício', details: 'Detalhe')
      create(:crm_ai_handoff)
    end

    it 'adds the conversations passed by the AI and the new cases, only what the person can open' do
      expect(cards[:ai_alerts]).to eq(4)
      expect(cards(agent)[:ai_alerts]).to eq(2)
      expect(cards(create(:user, account: account, role: :agent))[:ai_alerts]).to eq(0)
    end

    it 'leaves the emails out, as Atendimento does' do
      email_inbox = create(:channel_email, account: account).inbox
      create(:inbox_member, inbox: email_inbox, user: agent)
      mail = create(:conversation, account: account, inbox: email_inbox)
      create(:crm_ai_handoff, account: account, conversation: mail)
      SupportCase.create!(conversation: mail, title: 'Caso fictício', details: 'Detalhe')

      expect(cards[:ai_alerts]).to eq(4)
      expect(cards(agent)[:ai_alerts]).to eq(2)
    end

    it 'adds the AI spending alerts of the month, only for the administrators' do
      CrmAiBudgetAlert.create!(account: account, percent: 80, month: Crm::Ai::Budget.current_month(account), budget_cents: 2_500, spent_cents: 2_000)

      expect(cards[:ai_alerts]).to eq(5)
      expect(cards(agent)[:ai_alerts]).to eq(2)
    end

    it 'leaves the cases out when their module is off, and hides the card without AI agents' do
      account.disable_features!('support_cases')
      expect(cards[:ai_alerts]).to eq(2)

      account.disable_features!('ai_agents')
      expect(cards).to include(ai_alerts: nil, ai_failures: nil)
    end
  end

  describe 'AI failures' do
    before do
      create(:crm_ai_run, conversation: own_conversation, problem: 'timeout', outcome: 'not_sent')
      create(:crm_ai_run, conversation: own_conversation, problem: 'timeout', outcome: 'not_sent', created_at: 8.days.ago)
      create(:crm_ai_run, conversation: own_conversation)
      create(:crm_ai_run, problem: 'timeout', outcome: 'not_sent')
    end

    it 'counts the failures of the last 7 days, for administrators only' do
      expect(cards[:ai_failures]).to eq(1)
      expect(cards(agent)[:ai_failures]).to be_nil
    end
  end

  describe 'missed calls' do
    let(:channel) do
      create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
    end

    def receive_calls(enabled)
      channel.update_columns(provider_config: channel.provider_config.merge('receive_voice_calls' => enabled)) # rubocop:disable Rails/SkipsModelValidations
    end

    def missed_call(at)
      conversation = create(:conversation, account: account, inbox: channel.inbox)
      WhatsappVoiceCall.create!(account: account, inbox: channel.inbox, contact: conversation.contact, conversation: conversation,
                                provider_call_id: SecureRandom.hex(8), status: 'missed', created_at: at)
    end

    it 'counts calls without a return since the start of the day, 6 days ago' do
      receive_calls(true)
      travel_to(zone.local(2026, 12, 18, 10)) do
        missed_call(zone.local(2026, 12, 12, 0, 1))
        missed_call(zone.local(2026, 12, 11, 23, 59))

        expect(cards[:missed_calls]).to eq(1)
        expect(cards(agent)[:missed_calls]).to be_nil
      end
    end

    it 'hides the card when no inbox receives calls or the module is off' do
      missed_call(1.hour.ago)
      expect(cards[:missed_calls]).to be_nil

      receive_calls(true)
      expect(cards[:missed_calls]).to eq(1)

      account.disable_features!('whatsapp_calls')
      expect(cards[:missed_calls]).to be_nil
    end

    it 'shows the card for a phone inbox of the person' do
      phone = create(:channel_twilio_voice, account: account).inbox
      expect(cards(agent)[:missed_calls]).to be_nil

      create(:inbox_member, inbox: phone, user: agent)
      expect(cards(agent)[:missed_calls]).to eq(0)
    end
  end
end
