require 'rails_helper'

RSpec.describe Crm::Ai::DailyReadingEstimate do
  let(:account) { create(:account) }
  let(:attendant) { create(:user, account: account) }
  let!(:setting) { create(:crm_ai_setting, :active, account: account, self_learning_enabled: true) }

  before do
    stub_const("#{described_class}::DAYS", 2)
    allow(Crm::Ai::SelfLearningEstimate).to receive(:new).with(account)
                                                         .and_return(instance_double(Crm::Ai::SelfLearningEstimate, per_conversation_cents: 0.5))
  end

  def reply(conversation, at:, **attributes)
    create(:message, account: account, conversation: conversation, inbox: conversation.inbox, message_type: :outgoing,
                     sender: attendant, created_at: at, **attributes)
  end

  def background_run(kind, started_at:, cost_cents:, items_processed:, details: { 'daily' => 1 })
    create(:crm_ai_background_run, account: account, kind: kind, started_at: started_at, finished_at: started_at + 10.minutes,
                                   cost_cents: cost_cents, items_processed: items_processed, details: details)
  end

  it 'counts each conversation once a day, with replies of people, live and outside groups' do
    two_days = create(:conversation, account: account)
    reply(two_days, at: 1.hour.ago)
    reply(two_days, at: 25.hours.ago)
    twice_same_day = create(:conversation, account: account)
    reply(twice_same_day, at: 2.hours.ago)
    reply(twice_same_day, at: 2.hours.ago + 1.minute)
    reply(create(:conversation, account: account), at: 3.hours.ago)
    reply(create(:conversation, account: account), at: 1.hour.ago, private: true)
    reply(create(:conversation, account: account), at: 1.hour.ago, additional_attributes: { 'import' => { 'source' => 'x' } })
      .update_columns(sender_type: nil, sender_id: nil) # rubocop:disable Rails/SkipsModelValidations
    reply(create(:conversation, account: account, group_chat: true), at: 1.hour.ago)
    reply(create(:conversation, account: account), at: 5.days.ago)

    payload = described_class.new(account, setting).payload

    # 4 conversation-days in 2 days.
    expect(payload).to include(average_per_day: 2, conversations_per_day: 2, per_conversation_cents: 0.5, daily_cents: 1.0,
                               monthly_cents: 30.0, last_round: nil)
  end

  it 'reads up to the daily limit when the administrator chose one' do
    3.times { reply(create(:conversation, account: account), at: 1.hour.ago) }
    setting.update!(self_learning_daily_limit: 1)

    expect(described_class.new(account, setting).payload).to include(average_per_day: 2, conversations_per_day: 1, daily_cents: 0.5)
  end

  it 'shows what the last daily round really cost' do
    learning = background_run('self_learning', started_at: 3.hours.ago, cost_cents: 2, items_processed: 5)
    background_run('daily_audit', started_at: 1.hour.ago, cost_cents: 1.5, items_processed: 3)
    background_run('self_learning', started_at: 3.days.ago, cost_cents: 9, items_processed: 40)
    background_run('self_learning', started_at: 2.hours.ago, cost_cents: 7, items_processed: 1, details: {})
    create(:crm_ai_background_run, account: account, kind: 'daily_audit', status: 'running', started_at: 1.minute.ago, finished_at: nil,
                                   details: { 'daily' => 1 })

    round = described_class.new(account, setting).payload[:last_round]

    expect(round).to include(cost_cents: 3.5, conversations: 5, reviews: 3)
    expect(round[:finished_at]).to be > learning.finished_at
  end
end
