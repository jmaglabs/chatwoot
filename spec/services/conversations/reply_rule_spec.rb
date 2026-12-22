require 'rails_helper'

RSpec.describe Conversations::ReplyRule do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:colleague) { create(:user, account: account, role: :agent) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:conversation) { create(:conversation, account: account, assignee: nil) }

  def rule(user = agent)
    described_class.new(conversation: conversation, user: user)
  end

  describe 'answering the customer' do
    it 'is on by default' do
      expect(described_class.enabled?(account)).to be(true)
      expect(rule.refusal).to eq(:unassigned)
    end

    it 'lets only the assignee answer' do
      conversation.update!(assignee: colleague)

      expect(rule.can_reply?).to be(false)
      expect(rule.refusal).to eq(:assigned_to_other)
      expect(rule(admin).can_reply?).to be(false)
      expect(rule(colleague).can_reply?).to be(true)
    end

    it 'lets the people who also answer it answer, and pass it on' do
      conversation.update!(assignee: colleague)
      create(:inbox_member, inbox: conversation.inbox, user: agent)
      conversation.conversation_co_assignees.create!(user: agent)

      expect(rule.can_reply?).to be(true)
      expect(rule.can_change_assignee?(admin.id)).to be(true)
    end

    it 'lets everyone answer when the administrator turns it off' do
      account.update!(reply_only_assignee: false)

      expect(rule.can_reply?).to be(true)
    end

    it 'does not hold bots' do
      expect(described_class.new(conversation: conversation, user: create(:agent_bot)).can_reply?).to be(true)
    end
  end

  describe 'changing the assignee' do
    before { conversation.update!(assignee: colleague) }

    it 'is for the assignee and administrators' do
      expect(rule.can_change_assignee?(agent.id)).to be(false)
      expect(rule(colleague).can_change_assignee?(agent.id)).to be(true)
      expect(rule(admin).can_change_assignee?(agent.id)).to be(true)
    end

    it 'lets anyone take a conversation nobody has' do
      conversation.update!(assignee: nil)

      expect(rule.can_change_assignee?(agent.id)).to be(true)
    end

    it 'lets a person take it for themselves after the idle time' do
      account.update!(assignee_idle_minutes: 30)
      conversation.update!(waiting_since: 31.minutes.ago)

      expect(rule.idle_takeover?(agent.id)).to be(true)
      expect(rule.can_change_assignee?(agent.id)).to be(true)
      expect(rule.can_change_assignee?(admin.id)).to be(false)
      expect(rule.can_change_assignee?(nil)).to be(false)
    end

    it 'waits the whole idle time, and never when it is off' do
      conversation.update!(waiting_since: 29.minutes.ago)
      account.update!(assignee_idle_minutes: 30)
      expect(rule.idle_takeover?(agent.id)).to be(false)

      conversation.update!(waiting_since: 3.hours.ago)
      account.update!(assignee_idle_minutes: nil)
      expect(rule.idle_takeover?(agent.id)).to be(false)
    end

    it 'does not take a conversation whose customer was answered' do
      account.update!(assignee_idle_minutes: 15)
      conversation.update!(waiting_since: nil)

      expect(rule.idle_takeover?(agent.id)).to be(false)
    end
  end

  it 'keeps the idle time to the offered choices' do
    expect(account.update(assignee_idle_minutes: 45)).to be(false)
    expect(account.update(assignee_idle_minutes: 120)).to be(true)
    expect(described_class.idle_minutes(account.reload)).to eq(120)
  end
end
