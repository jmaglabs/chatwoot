require 'rails_helper'

RSpec.describe SupportCase do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:member) { create(:user, account: account, role: :agent) }
  let(:other_agent) { create(:user, account: account, role: :agent) }
  let!(:admin) { create(:user, account: account, role: :administrator) }
  let(:support_case) { described_class.create!(conversation: conversation, title: 'Preço do atacado', details: 'Confirmar o preço') }

  before { create(:inbox_member, inbox: inbox, user: member) }

  it 'rings the team when it is opened' do
    expect { support_case }
      .to have_enqueued_job(Crm::SupportCases::NotifyTeamJob).with(kind_of(Integer), Crm::SupportCases::NOTIFY_OPENED)
  end

  describe '#team_to_notify' do
    it 'is the inbox members and the administrators' do
      other_agent
      expect(support_case.team_to_notify).to contain_exactly(member, admin)
    end

    it 'is the person who took the case and the administrators while it is theirs' do
      support_case.acknowledge!(other_agent)
      expect(support_case.team_to_notify).to contain_exactly(other_agent, admin)
    end
  end

  describe 'reminders' do
    before do
      support_case.update_columns(reminders_sent: 2, last_reminded_at: 1.hour.ago) # rubocop:disable Rails/SkipsModelValidations
    end

    it 'start again when the team moves the case' do
      support_case.reload.acknowledge!(member)
      expect(support_case.reload).to have_attributes(reminders_sent: 0, last_reminded_at: nil)
    end

    it 'count from the last reminder' do
      expect(support_case.reload.stalled_since).to eq(support_case.last_reminded_at)
    end
  end

  it 'gives the notifications its title and conversation' do
    expect(support_case.push_event_data)
      .to eq(id: support_case.id, title: 'Preço do atacado', status: 'open', conversation_id: conversation.display_id)
  end
end
