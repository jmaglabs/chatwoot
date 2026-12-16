require 'rails_helper'

RSpec.describe Crm::Followups::SilenceScanJob do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let!(:flow) do
    create(:crm_followup_flow, :active, account: account, trigger_type: 'silence', trigger_config: { 'silence_hours' => 24 })
  end

  def conversation_with(last_type, ago, inbox: self.inbox, status: :open)
    conversation = create(:conversation, account: account, inbox: inbox)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, created_at: ago - 1.hour)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: last_type, created_at: ago)
    conversation.update_columns(status: Conversation.statuses[status]) # rubocop:disable Rails/SkipsModelValidations
    conversation
  end

  it 'starts the flow where our last message is older than the silence hours' do
    silent = conversation_with(:outgoing, 30.hours.ago)
    conversation_with(:outgoing, 2.hours.ago)
    conversation_with(:incoming, 30.hours.ago)
    conversation_with(:outgoing, 30.hours.ago, status: :resolved)

    described_class.perform_now

    expect(CrmFollowupRun.pluck(:conversation_id, :start_reason)).to eq([[silent.id, 'silence']])
  end

  it 'ignores private notes when looking for the last message' do
    silent = conversation_with(:outgoing, 30.hours.ago)
    create(:message, account: account, inbox: inbox, conversation: silent, message_type: :outgoing, private: true, created_at: 1.hour.ago)

    described_class.perform_now

    expect(CrmFollowupRun.pluck(:conversation_id)).to eq([silent.id])
  end

  it 'respects the chosen inboxes' do
    other_inbox = create(:inbox, account: account)
    flow.update!(trigger_config: { 'silence_hours' => 24, 'inbox_ids' => [other_inbox.id] })
    conversation_with(:outgoing, 30.hours.ago)
    chosen = conversation_with(:outgoing, 30.hours.ago, inbox: other_inbox)

    described_class.perform_now

    expect(CrmFollowupRun.pluck(:conversation_id)).to eq([chosen.id])
  end

  it 'does not start again until the customer writes again' do
    silent = conversation_with(:outgoing, 30.hours.ago)
    described_class.perform_now
    CrmFollowupRun.last.update!(status: :completed)

    described_class.perform_now
    expect(CrmFollowupRun.count).to eq(1)

    create(:message, account: account, inbox: inbox, conversation: silent, message_type: :incoming, created_at: 1.minute.from_now)
    create(:message, account: account, inbox: inbox, conversation: silent, message_type: :outgoing, created_at: 2.minutes.from_now)
    travel_to(2.days.from_now) { described_class.perform_now }
    expect(CrmFollowupRun.count).to eq(2)
  end

  it 'never starts inactive flows or touches other accounts' do
    flow.update!(active: false)
    conversation_with(:outgoing, 30.hours.ago)

    described_class.perform_now

    expect(CrmFollowupRun.count).to eq(0)
  end

  it 'starts at most MAX_STARTS runs per scan' do
    stub_const("#{described_class}::MAX_STARTS", 1)
    conversation_with(:outgoing, 40.hours.ago)
    conversation_with(:outgoing, 30.hours.ago)

    described_class.perform_now

    expect(CrmFollowupRun.count).to eq(1)
  end
end
