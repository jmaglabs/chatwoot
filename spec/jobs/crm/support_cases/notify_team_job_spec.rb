require 'rails_helper'

RSpec.describe Crm::SupportCases::NotifyTeamJob do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:member) { create(:user, account: account, role: :agent) }
  let!(:outsider) { create(:user, account: account, role: :agent) }
  let!(:admin) { create(:user, account: account, role: :administrator) }
  let(:support_case) { SupportCase.create!(conversation: conversation, title: 'Prazo de entrega', details: 'Confirmar o prazo') }

  before { create(:inbox_member, inbox: inbox, user: member) }

  def case_notifications
    Notification.where(notification_type: Crm::SupportCases::NOTIFY_OPENED, secondary_actor: support_case)
  end

  it 'puts the new case in the bell of the inbox members and the administrators' do
    described_class.perform_now(support_case.id, Crm::SupportCases::NOTIFY_OPENED)

    expect(case_notifications.pluck(:user_id)).to contain_exactly(member.id, admin.id)
    expect(case_notifications.first.primary_actor).to eq(conversation)
    expect(outsider.notifications.count).to eq(0)
  end

  it 'sends the e-mail to whoever keeps the case e-mails on' do
    expect { described_class.perform_now(support_case.id, Crm::SupportCases::NOTIFY_OPENED) }
      .to have_enqueued_job(Notification::EmailNotificationJob).at_least(:once)
  end

  it 'does nothing for a closed case, an unknown type or an account without cases' do
    support_case.resolve!(resolution: 'Resolvido', user: admin)
    described_class.perform_now(support_case.id, Crm::SupportCases::NOTIFY_OPENED)
    expect(case_notifications.count).to eq(0)

    other = SupportCase.create!(conversation: create(:conversation, account: account, inbox: inbox), title: 'X', details: 'Y')
    described_class.perform_now(other.id, 'conversation_creation')
    account.disable_features!('support_cases')
    described_class.perform_now(other.id, Crm::SupportCases::NOTIFY_OPENED)
    expect(Notification.where(secondary_actor: other).count).to eq(0)
  end
end
