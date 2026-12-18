require 'rails_helper'

RSpec.describe 'Super Admin WhatsApp service window', type: :request do
  let(:super_admin) { create(:super_admin) }
  let(:path) { super_admin_whatsapp_service_window_path }
  let(:settings) { Whatsapp::ServiceWindow::Settings }
  let(:history) { Whatsapp::ServiceWindow::SettingsChange.history }
  let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:contact_inbox) { create(:contact_inbox, inbox: channel.inbox, source_id: '5511999990000') }
  let(:conversation) do
    create(:conversation, account: channel.account, inbox: channel.inbox, contact: contact_inbox.contact, contact_inbox: contact_inbox)
  end

  before { GlobalConfig.clear_cache }
  after { GlobalConfig.clear_cache }

  def page
    Nokogiri::HTML(response.body)
  end

  def text(selector)
    page.css(selector).text.squish
  end

  def words(key, **)
    I18n.t("super_admin.whatsapp_service_windows.#{key}", **)
  end

  def log(type, **attributes)
    WhatsappServiceWindowEvent.create!(account: channel.account, inbox: channel.inbox, contact_inbox: contact_inbox, conversation: conversation,
                                       event_key: SecureRandom.hex(4), event_type: type, occurred_at: Time.zone.parse('2026-12-18 15:00'),
                                       effect: 'none', **attributes)
  end

  it 'is refused to who is not a super admin' do
    expect_refused = lambda do
      get path
      expect(response).to have_http_status(:redirect)
      patch path, params: { settings: { standard_hours: '12' } }
      expect(response).to have_http_status(:redirect)
    end

    expect_refused.call
    sign_in(create(:user, account: channel.account, role: :administrator), scope: :user)
    expect_refused.call

    expect(settings.current.values).to eq(settings::DEFAULTS)
    expect(history).to be_empty
  end

  context 'when signed in' do
    before { sign_in(super_admin, scope: :super_admin) }

    it 'shows the rule of Meta, the choice and what is applied for each event, and only offers what Meta allows' do
      get path

      expect(response).to have_http_status(:success)
      rows = page.css('[data-window-event]')
      expect(rows.pluck('data-window-event')).to eq(Whatsapp::ServiceWindow::Policy::EVENTS.keys)
      expect(page.css('[data-window-event] select').map { |select| select['name'][/\[(\w+)\]\z/, 1] })
        .to eq(Whatsapp::ServiceWindow::Policy::CONFIGURABLE_EVENTS)
      expect(text('[data-window-event=outbound_call_unanswered]')).to include(words('policy.not_confirmed'), words('locked'))
      expect(text('[data-window-event=agent_message]')).to include(words('policy.not_allowed'), words('choices.none'))
      expect(rows.css('a[href^="https://developers.facebook.com/"]').size).to eq(rows.size)
      expect(response.body).not_to match(/translation missing/i)
    end

    it 'has a link in the settings menu and in the overview' do
      get super_admin_settings_path

      expect(page.css("a[href='#{path}']").size).to be >= 2
    end

    it 'saves a change that is valid for the window at once' do
      create(:message, account: channel.account, inbox: channel.inbox, conversation: conversation, message_type: :incoming, created_at: 13.hours.ago)
      expect(Conversation.find(conversation.id).can_reply?).to be(true)

      patch path, params: { settings: { standard_hours: '12', automatic_control: '1' }, reason: 'Prazo menor' }

      expect(response).to redirect_to(path)
      expect(flash[:notice]).to eq(words('update.saved'))
      expect(Conversation.find(conversation.id).can_reply?).to be(false)

      get path, params: { view: 'history' }
      expect(text('[data-window-change]')).to include(super_admin.name, words('fields.standard_hours.label'), 'Prazo menor',
                                                      words('history.from_to', from: words('hours', count: 24), to: words('hours', count: 12)))
    end

    it 'refuses more than Meta allows and shows why, with what was typed' do
      patch path, params: { settings: { standard_hours: '72', events: { agent_message: 'opens', inbound_call_answered: 'opens' } } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(text('#window_standard_hours_error')).to eq(words('errors.standard_hours_invalid'))
      expect(page.at_css('#window_standard_hours')['value']).to eq('72')
      expect(text('[data-window-event=agent_message]')).to include(words('errors.event_blocked'), words('choices.none'))
      expect(page.at_css('#window_event_inbound_call_answered option[selected]')['value']).to eq('opens')
      expect(settings.current.values).to eq(settings::DEFAULTS)
    end

    it 'says when nothing changed and ignores a request without settings' do
      patch path, params: { settings: 'x' }

      expect(flash[:notice]).to eq(words('update.unchanged'))
      expect(history).to be_empty
    end

    it 'restores the default settings without saving what was typed, and keeps the history' do
      patch path, params: { settings: { call_events_enabled: '0', events: { inbound_call_answered: 'none' } } }
      patch path, params: { settings: { standard_hours: '5' }, restore_defaults: '1' }

      expect(flash[:notice]).to eq(words('update.restored'))
      expect(settings.current.values).to eq(settings::DEFAULTS)
      get path, params: { view: 'history' }
      expect(page.css('[data-window-change]').size).to eq(2)
      expect(text('[data-window-change]')).to include(words('history.restored'), words('history.event', event: words('events.inbound_call_answered')))
    end

    it 'lists the calls with what each one did and the rule that decided, without data of the customer' do
      log('inbound_call_answered', direction: 'inbound', status: 'completed', effect: 'opened', reason: 'rule_inbound_call_answered')
      log('outbound_call_unanswered', direction: 'outbound', status: 'missed', reason: 'blocked_not_confirmed')
      log('ad_interaction', reason: 'blocked_not_confirmed')

      get path, params: { view: 'calls' }

      expect(page.css('[data-window-log]').size).to eq(2)
      expect(text('[data-window-log]')).to include(words('effects.opened'), words('directions.outbound'), words('call_statuses.missed'),
                                                   words('reasons.blocked_not_confirmed'), '15:00 UTC')
      expect(response.body).not_to include(contact_inbox.source_id)
      expect(response.body).not_to include(contact_inbox.contact.name)
    end

    it 'does not call a call that still rings unanswered' do
      log('inbound_call_unanswered', direction: 'inbound', status: 'ringing', reason: 'waiting_call')

      get path, params: { view: 'calls' }

      expect(text('[data-window-log]')).to include(words('events.call_ringing'))
      expect(text('[data-window-log]')).not_to include(words('events.inbound_call_unanswered'))
    end

    it 'shows the window of a conversation and the conditions of the ad' do
      WhatsappServiceWindow.create!(account: channel.account, inbox: channel.inbox, contact_inbox: contact_inbox,
                                    last_customer_window_activity_at: 1.hour.ago, last_activity_type: 'inbound_call_answered',
                                    last_ad_interaction_at: 2.hours.ago, free_entry_point_started_at: 1.hour.ago,
                                    free_entry_point_expires_at: 71.hours.from_now)
      log('ad_interaction', reason: 'blocked_not_confirmed', details: { ad_id: '120' })

      get path, params: { view: 'conversations', account: channel.account_id, conversation: conversation.display_id }

      expect(text('[data-window-lookup=service]')).to include(words('window_statuses.open'), words('events.inbound_call_answered'))
      expect(text('[data-window-lookup=free_entry_point]')).to include(words('free_entry_point_statuses.active'), '120',
                                                                       words('lookup.from_settings'))
      expect(response.body).not_to match(/translation missing/i)
    end

    it 'says when the conversation does not exist or its channel has no window' do
      get path, params: { view: 'conversations', account: channel.account_id, conversation: '999999' }
      expect(response.body).to include(words('lookup.not_found.title'))

      other = create(:conversation, account: channel.account)
      get path, params: { view: 'conversations', account: channel.account_id, conversation: other.display_id }
      expect(response.body).to include(words('lookup.without_window.title'))
    end

    it 'has every text in both languages' do
      reasons = %w[rule_outbound_call_answered older_event off_in_settings blocked_confirmed blocked_not_confirmed waiting_call without_time
                   billing_only]
      reasons.each { |reason| log('outbound_call_answered', reason: reason) }
      WhatsappVoiceCall::STATUSES.each { |status| log('inbound_call_answered', status: status, reason: 'older_event') }

      %w[en pt_BR].each do |locale|
        allow(I18n).to receive(:default_locale).and_return(locale.to_sym)
        SuperAdmin::WhatsappServiceWindowsController::VIEWS.each do |view|
          get path, params: { view: view, account: channel.account_id, conversation: conversation.display_id }
          expect(response).to have_http_status(:success)
          expect(response.body).not_to match(/translation[ _]missing/i)
        end
      end
    end
  end
end
