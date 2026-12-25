require 'rails_helper'

RSpec.describe Crm::Ai::SelfLearningTargets do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }

  it 'takes the conversations with a reply of a person, also imported ones, the newest first' do
    old = learning_conversation(account, at: 3.days.ago, inbox: inbox)
    imported = learning_conversation(account, at: 2.hours.ago, inbox: inbox, imported: true)
    learning_conversation(account, at: 1.hour.ago, inbox: inbox, human_reply: false)
    learning_conversation(create(:account), at: 1.hour.ago)

    targets = described_class.new(account, range: 7.days.ago..Time.current)

    expect(targets.ids).to eq([imported.id, old.id])
    expect(targets.count).to eq(2)
  end

  it 'leaves out WhatsApp groups' do
    kept = learning_conversation(account, at: 2.hours.ago, inbox: inbox)
    learning_conversation(account, at: 1.hour.ago, inbox: inbox).update_columns(group_chat: true) # rubocop:disable Rails/SkipsModelValidations

    expect(described_class.new(account).ids).to eq([kept.id])
  end

  it 'keeps to the period and the inbox' do
    recent = learning_conversation(account, at: 1.day.ago, inbox: inbox)
    learning_conversation(account, at: 40.days.ago, inbox: inbox)
    learning_conversation(account, at: 1.day.ago)

    expect(described_class.new(account, range: 7.days.ago..Time.current, inbox_id: inbox.id.to_s).ids).to eq([recent.id])
    expect(described_class.new(account, inbox_id: inbox.id).count).to eq(2)
  end

  it 'leaves out a conversation already read until it changes' do
    conversation = learning_conversation(account, at: 2.hours.ago, inbox: inbox)
    CrmAiLearningRead.mark!(conversation)
    targets = -> { described_class.new(account) }

    expect(targets.call.ids).to be_empty
    expect(targets.call.include?(conversation.id)).to be(false)

    conversation.update_columns(last_activity_at: 1.minute.from_now) # rubocop:disable Rails/SkipsModelValidations
    expect(targets.call.ids).to eq([conversation.id])
  end

  it 'leaves out a conversation that gave a suggestion after its last activity, but not an instruction' do
    suggested = learning_conversation(account, at: 2.hours.ago, inbox: inbox)
    create(:crm_knowledge_suggestion, account: account, source_conversation: suggested)
    coached = learning_conversation(account, at: 2.hours.ago, inbox: inbox)
    create(:crm_knowledge_suggestion, :instruction, account: account, source_conversation: coached)

    expect(described_class.new(account).ids).to eq([coached.id])
  end

  it 'reads at most MAX_PER_RUN at once' do
    stub_const("#{described_class}::MAX_PER_RUN", 1)
    learning_conversation(account, at: 2.hours.ago, inbox: inbox)
    newest = learning_conversation(account, at: 1.hour.ago, inbox: inbox)

    targets = described_class.new(account)
    expect([targets.ids, targets.count]).to eq([[newest.id], 2])
  end

  it 'turns the period of the screen into days of the account, or the whole history' do
    now = Time.zone.parse('2026-12-24 15:00:00 UTC')
    range = described_class.range_for('7', account, now: now)

    expect(range.begin).to eq(now.in_time_zone(Crm::AiTeam.timezone(account)).beginning_of_day - 6.days)
    expect(range.end).to eq(now)
    expect(described_class.range_for('all', account)).to be_nil
    expect(described_class.range_for('9999', account, now: now)).to eq(range)
  end
end
