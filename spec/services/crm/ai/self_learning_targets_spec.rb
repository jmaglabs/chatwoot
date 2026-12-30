require 'rails_helper'

RSpec.describe Crm::Ai::SelfLearningTargets do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }

  def ids(targets)
    targets.batch(50).map(&:id)
  end

  it 'takes the conversations with a reply of a person, also imported ones, the newest first' do
    old = learning_conversation(account, at: 3.days.ago, inbox: inbox)
    imported = learning_conversation(account, at: 2.hours.ago, inbox: inbox, imported: true)
    learning_conversation(account, at: 1.hour.ago, inbox: inbox, human_reply: false)
    learning_conversation(create(:account), at: 1.hour.ago)

    targets = described_class.new(account, range: 7.days.ago..Time.current)

    expect(ids(targets)).to eq([imported.id, old.id])
    expect(targets.count).to eq(2)
  end

  it 'leaves out WhatsApp groups' do
    kept = learning_conversation(account, at: 2.hours.ago, inbox: inbox)
    learning_conversation(account, at: 1.hour.ago, inbox: inbox).update_columns(group_chat: true) # rubocop:disable Rails/SkipsModelValidations

    expect(ids(described_class.new(account))).to eq([kept.id])
  end

  it 'keeps to the period and the inbox' do
    recent = learning_conversation(account, at: 1.day.ago, inbox: inbox)
    learning_conversation(account, at: 40.days.ago, inbox: inbox)
    learning_conversation(account, at: 1.day.ago)

    expect(ids(described_class.new(account, range: 7.days.ago..Time.current, inbox_id: inbox.id.to_s))).to eq([recent.id])
    expect(described_class.new(account, inbox_id: inbox.id).count).to eq(2)
  end

  it 'leaves out a conversation already read until it changes' do
    conversation = learning_conversation(account, at: 2.hours.ago, inbox: inbox)
    CrmAiLearningRead.mark!(conversation)
    targets = -> { described_class.new(account) }

    expect(ids(targets.call)).to be_empty
    expect(targets.call.include?(conversation.id)).to be(false)

    conversation.update_columns(last_activity_at: 1.minute.from_now, last_message_at: 1.minute.from_now) # rubocop:disable Rails/SkipsModelValidations
    expect(ids(targets.call)).to eq([conversation.id])
  end

  it 'leaves out a conversation that gave a suggestion after its last activity, but not an instruction' do
    suggested = learning_conversation(account, at: 2.hours.ago, inbox: inbox)
    create(:crm_knowledge_suggestion, account: account, source_conversation: suggested)
    coached = learning_conversation(account, at: 2.hours.ago, inbox: inbox)
    create(:crm_knowledge_suggestion, :instruction, account: account, source_conversation: coached)

    expect(ids(described_class.new(account))).to eq([coached.id])
  end

  it 'counts all of the period and takes at most the limit, from where the last batch ended' do
    at = 3.hours.ago
    old = learning_conversation(account, at: at, inbox: inbox)
    same_time = learning_conversation(account, at: at, inbox: inbox)
    newest = learning_conversation(account, at: 1.hour.ago, inbox: inbox)

    targets = described_class.new(account, limit: 2)
    expect([targets.count, targets.size]).to eq([3, 2])
    expect(described_class.new(account, limit: 9).size).to eq(3)

    first = targets.batch(2)
    expect(first).to eq([newest, same_time])
    expect(targets.batch(2, after: [first.last.message_time, first.last.id])).to eq([old])
  end

  describe '.range_for' do
    let(:now) { Time.zone.parse('2026-12-24 15:00:00 UTC') }
    let(:zone) { ActiveSupport::TimeZone[Crm::AiTeam.timezone(account)] }

    def range(period, **)
      described_class.range_for(period, account, now: now, **)
    end

    it 'turns 7, 30 and 90 days into days of the account' do
      expect(range('7')).to eq((now.in_time_zone(zone).beginning_of_day - 6.days)..now)
      expect(range('30').begin).to eq(now.in_time_zone(zone).beginning_of_day - 29.days)
      expect(range('90').begin).to eq(now.in_time_zone(zone).beginning_of_day - 89.days)
    end

    it 'takes both days of a custom period, up to now' do
      custom = range('custom', from: '2026-12-01', to: '2026-12-10')
      expect(custom.begin).to eq(zone.local(2026, 12, 1))
      expect(custom.end).to eq(zone.local(2026, 12, 10).end_of_day)
      expect(range('custom', from: '2026-12-20', to: '2026-12-31').end).to eq(now)
    end

    it 'has no start for every period' do
      expect(range('all')).to have_attributes(begin: nil, end: now)
    end

    it 'has no range for another period or wrong dates' do
      expect(%w[365 0].map { |period| range(period) }).to all(be_nil)
      expect(range('custom')).to be_nil
      expect(range('custom', from: '2026-12-10', to: '2026-12-01')).to be_nil
      expect(range('custom', from: '2026-12-26', to: '2026-12-31')).to be_nil
      expect(range('custom', from: '2026-02-31', to: '2026-12-01')).to be_nil
    end
  end
end
