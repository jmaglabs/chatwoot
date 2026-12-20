require 'rails_helper'

RSpec.describe Crm::SupportCases::RemindStaleJob do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let!(:admin) { create(:user, account: account, role: :administrator) }
  let!(:support_case) { SupportCase.create!(conversation: conversation, title: 'Troca', details: 'Confirmar a troca') }

  def stale_notifications
    Notification.where(notification_type: Crm::SupportCases::NOTIFY_STALE, secondary_actor: support_case)
  end

  def run_at(time)
    travel_to(time) { described_class.perform_now }
    support_case.reload
  end

  it 'reminds the team every 24 hours, 3 times, by default' do
    expect(run_at(23.hours.from_now).reminders_sent).to eq(0)
    expect(run_at(25.hours.from_now).reminders_sent).to eq(1)
    expect(stale_notifications.pluck(:user_id)).to eq([admin.id])
    expect(run_at(30.hours.from_now).reminders_sent).to eq(1)
    expect(run_at(50.hours.from_now).reminders_sent).to eq(2)
    expect(run_at(75.hours.from_now).reminders_sent).to eq(3)
    expect(run_at(200.hours.from_now).reminders_sent).to eq(3)
  end

  it 'follows the interval and the maximum of the account' do
    account.update!(settings: account.settings.merge('case_reminder_interval_hours' => 2, 'case_reminder_max' => 1))

    expect(run_at(3.hours.from_now).reminders_sent).to eq(1)
    expect(run_at(6.hours.from_now).reminders_sent).to eq(1)
  end

  it 'does not remind when the account turned it off' do
    account.update!(settings: account.settings.merge('case_reminder_enabled' => false))

    expect(run_at(25.hours.from_now).reminders_sent).to eq(0)
    expect(stale_notifications.count).to eq(0)
  end

  it 'does not remind a case that waits for the customer or is closed' do
    support_case.update!(waiting_on: SupportCase::WAITING_CUSTOMER)
    expect(run_at(25.hours.from_now).reminders_sent).to eq(0)

    support_case.update!(waiting_on: nil)
    support_case.resolve!(resolution: 'Resolvido', user: admin)
    expect(run_at(50.hours.from_now).reminders_sent).to eq(0)
  end

  it 'counts again after the team moves the case' do
    run_at(25.hours.from_now)
    travel_to(26.hours.from_now) { support_case.acknowledge!(admin) }

    expect(support_case.reload.reminders_sent).to eq(0)
    expect(run_at(40.hours.from_now).reminders_sent).to eq(0)
    expect(run_at(51.hours.from_now).reminders_sent).to eq(1)
  end
end
