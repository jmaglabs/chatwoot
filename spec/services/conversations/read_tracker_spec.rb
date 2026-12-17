require 'rails_helper'

RSpec.describe Conversations::ReadTracker do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:agent) { create(:user, account: account) }
  let(:start) { Time.zone.parse('2026-12-17 10:00:00') }

  def message_at(time, **attrs)
    travel_to(time) do
      create(:message, account: account, inbox: conversation.inbox, conversation: conversation, message_type: :incoming, **attrs)
    end
  end

  def read_at(time, user: agent)
    travel_to(time) { described_class.new(conversation: conversation, user: user).perform }
  end

  def reads
    ConversationRead.where(conversation: conversation).order(:read_at).pluck(:user_id, :read_at)
  end

  it 'records the first time an agent opens a conversation with messages' do
    message_at(start)
    read_at(start + 1.minute)

    expect(reads).to eq([[agent.id, start + 1.minute]])
  end

  it 'adds nothing when the agent reopens without new messages' do
    message_at(start)
    read_at(start + 1.minute)
    read_at(start + 5.minutes)

    expect(reads.size).to eq(1)
  end

  it 'records again after a new message' do
    message_at(start)
    read_at(start + 1.minute)
    message_at(start + 2.minutes)
    read_at(start + 3.minutes)

    expect(reads.map(&:last)).to eq([start + 1.minute, start + 3.minutes])
  end

  it 'ignores activity messages and empty conversations' do
    read_at(start)
    message_at(start, message_type: :activity)
    read_at(start + 1.minute)

    expect(reads).to be_empty
  end

  it 'keeps one history per agent' do
    other = create(:user, account: account)
    message_at(start)
    read_at(start + 1.minute)
    read_at(start + 2.minutes, user: other)

    expect(reads.map(&:first)).to eq([agent.id, other.id])
  end

  it 'ignores callers that are not agents' do
    message_at(start)
    read_at(start + 1.minute, user: create(:agent_bot))

    expect(reads).to be_empty
  end

  it 'never stops the conversation from opening when recording fails' do
    message_at(start)
    allow(ConversationRead).to receive(:create!).and_raise(ActiveRecord::StatementInvalid, 'falha fictícia')
    allow(Rails.logger).to receive(:error)

    expect { read_at(start + 1.minute) }.not_to raise_error
    expect(Rails.logger).to have_received(:error).with(/ReadTracker/)
  end
end
