require 'rails_helper'

# The answer for many conversations must be the one State gives for each of them. Only made up data.
describe Whatsapp::ServiceWindow::EndingSoon do
  let(:now) { Time.zone.parse('2026-12-18 15:00:00') }
  let(:account) { create(:account) }
  let(:whatsapp) { whatsapp_inbox('whatsapp_cloud') }

  before { travel_to(now) }

  after { GlobalConfig.clear_cache }

  def configure(values)
    InstallationConfig.find_or_initialize_by(name: Whatsapp::ServiceWindow::Settings::CONFIG_NAME).update!(value: values, locked: true)
    GlobalConfig.clear_cache
  end

  def whatsapp_inbox(provider)
    create(:channel_whatsapp, account: account, provider: provider, sync_templates: false, validate_provider_config: false).inbox
  end

  # `message`: when the customer wrote; `recorded`: the last activity in the record of the window.
  def talk(inbox, message: nil, recorded: nil)
    create(:conversation, account: account, inbox: inbox).tap do |conversation|
      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, created_at: message) if message
      if recorded
        WhatsappServiceWindow.create!(account: account, inbox: inbox, contact_inbox: conversation.contact_inbox,
                                      last_customer_window_activity_at: recorded, last_activity_type: 'customer_message')
      end
    end
  end

  def listed
    described_class.new(account).among(account.conversations)
  end

  def by_state
    state = Whatsapp::ServiceWindow::State
    account.conversations.reload.select { |conversation| state.applicable?(conversation.inbox) && state.new(conversation).ending_soon? }
  end

  it 'lists the windows that close within the next hour, up to the borders' do
    one_hour_left = talk(whatsapp, message: 23.hours.ago)
    one_second_left = talk(whatsapp, message: 24.hours.ago + 1.second)
    talk(whatsapp, message: 23.hours.ago + 1.second)
    talk(whatsapp, message: 24.hours.ago)
    talk(whatsapp)

    expect(listed).to contain_exactly(one_hour_left, one_second_left)
    expect(by_state).to match_array(listed)
  end

  it 'counts from the record of the window, and from the messages only without a record' do
    renewed_by_call = talk(whatsapp, message: 23.5.hours.ago, recorded: 1.hour.ago)
    recorded = talk(whatsapp, message: 3.days.ago, recorded: 23.5.hours.ago)

    expect(listed).to contain_exactly(recorded)
    expect(by_state).to match_array(listed)

    configure('automatic_control' => false)
    expect(listed).to contain_exactly(renewed_by_call)
    expect(by_state).to match_array(listed)
  end

  it 'counts from the last message of the customer, not from the answers' do
    waiting = talk(whatsapp, message: 23.5.hours.ago)
    create(:message, account: account, inbox: whatsapp, conversation: waiting, message_type: :outgoing)
    create(:message, account: account, inbox: whatsapp, conversation: talk(whatsapp, message: 23.5.hours.ago), message_type: :incoming)

    expect(listed).to contain_exactly(waiting)
    expect(by_state).to match_array(listed)
  end

  it 'follows the duration of the Super Admin' do
    configure('standard_hours' => 20)
    ending = talk(whatsapp, message: 19.5.hours.ago)
    talk(whatsapp, message: 23.5.hours.ago)

    expect(listed).to contain_exactly(ending)
    expect(by_state).to match_array(listed)
  end

  it 'has only the inboxes with a service window' do
    twilio = create(:channel_twilio_sms, medium: :whatsapp, account: account).inbox
    sms = create(:channel_twilio_sms, account: account).inbox
    waha = whatsapp_inbox('waha')
    ending = talk(twilio, message: 23.5.hours.ago)
    [sms, waha, create(:inbox, account: account)].each { |inbox| talk(inbox, message: 23.5.hours.ago) }
    whatsapp_of_another_account = create(:channel_whatsapp, sync_templates: false, validate_provider_config: false).inbox

    expect(described_class.new(account).inbox_ids).to contain_exactly(twilio.id)
    expect(described_class.new(account).inbox_ids).not_to include(whatsapp_of_another_account.id)
    expect(listed).to contain_exactly(ending)
    expect(by_state).to match_array(listed)
  end
end
