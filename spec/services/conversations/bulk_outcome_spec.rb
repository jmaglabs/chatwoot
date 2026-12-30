require 'rails_helper'

RSpec.describe Conversations::BulkOutcome do
  let(:account) { create(:account, new_conversations_pending: true) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:colleague) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let!(:waiting) { create_list(:conversation, 2, account: account, inbox: inbox, assignee: nil) }
  let!(:open) { create(:conversation, account: account, inbox: inbox, assignee: nil).tap { |item| open_with(item, colleague) } }

  before { [agent, colleague].each { |user| create(:inbox_member, inbox: inbox, user: user) } }

  after { Current.reset }

  def open_with(conversation, user)
    Current.user = user
    conversation.update!(assignee: user)
    Current.reset
  end

  def params(fields, ids: [*waiting, open].map(&:display_id))
    { type: 'Conversation', ids: ids, fields: fields }.with_indifferent_access
  end

  def outcome(...)
    described_class.new(account: account, user: agent, params: params(...)).perform
  end

  # What the job really leaves behind has to match what the screen was told.
  def changed_by_job(fields)
    BulkActionsJob.perform_now(account: account, user: agent, params: params(fields))
    [*waiting, open].map(&:reload)
  end

  it 'refuses what is with a colleague' do
    expect(outcome({ status: 'resolved' })).to eq(updated: 2, refused: { assigned_to_other: 1 })
    expect(outcome({ team_id: create(:team, account: account).id })).to eq(updated: 2, refused: { assigned_to_other: 1 })
    expect(changed_by_job({ status: 'resolved' }).map(&:status)).to eq(%w[resolved resolved open])
  end

  it 'refuses to leave with nobody the ones of the person' do
    [*waiting, open].each { |item| open_with(item, agent) }
    expect(outcome({ assignee_id: nil })).to eq(updated: 0, refused: { assigned_to_other: 3 })
  end

  it 'refuses to snooze the ones nobody took' do
    open_with(open, agent)
    expect(outcome({ status: 'snoozed' })).to eq(updated: 1, refused: { take_before_snooze: 2 })
    expect(changed_by_job({ status: 'snoozed' }).map(&:status)).to eq(%w[pending pending snoozed])
  end

  it 'refuses to send an open one back to pending' do
    open_with(open, agent)
    expect(outcome({ status: 'pending' })).to eq(updated: 2, refused: { no_return: 1 })
    expect(changed_by_job({ status: 'pending' }).map(&:status)).to eq(%w[pending pending open])
  end

  it 'refuses nothing to resolve or open the ones of the person' do
    open_with(open, agent)
    expect(outcome({ status: 'resolved' })).to eq(updated: 3, refused: {})
    expect(outcome({ status: 'open' })).to eq(updated: 3, refused: {})
  end

  it 'refuses to pass on the conversation of a colleague' do
    expect(outcome({ assignee_id: agent.id })).to eq(updated: 2, refused: { assigned_to_other: 1 })
    expect(changed_by_job({ assignee_id: agent.id }).map(&:assignee)).to eq([agent, agent, colleague])
  end

  it 'counts the ones the person cannot reach' do
    open_with(open, agent)
    other = create(:conversation, account: account)
    expect(outcome({ status: 'resolved' }, ids: [open.display_id.to_s, open.display_id, other.display_id]))
      .to eq(updated: 1, refused: { no_access: 1 })
  end

  it 'refuses no snooze in an account without the rule' do
    account.update!(new_conversations_pending: nil, reply_only_assignee: false)
    expect(outcome({ status: 'snoozed' })).to eq(updated: 3, refused: {})
  end
end
