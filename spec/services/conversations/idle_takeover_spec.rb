require 'rails_helper'

RSpec.describe Conversations::IdleTakeover do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:previous) { create(:user, account: account, role: :agent, name: 'Ana [TESTE]') }
  let(:taker) { create(:user, account: account, role: :agent, name: 'Bruno [TESTE]') }
  let(:conversation) { create(:conversation, account: account, assignee: taker) }

  before { [previous, taker].each { |user| create(:inbox_member, inbox: conversation.inbox, user: user) } }

  it 'notes who took the conversation, from whom and why, and tells the colleague' do
    described_class.new(conversation: conversation, user: taker, previous: previous, waiting_since: 40.minutes.ago).record

    note = conversation.messages.activity.last
    expect(note.content).to include('Bruno [TESTE]', 'Ana [TESTE]', '40')
    expect(previous.notifications.last).to have_attributes(notification_type: 'conversation_taken_over', primary_actor: conversation,
                                                           secondary_actor: taker)
  end

  it 'does nothing without a colleague' do
    expect do
      described_class.new(conversation: conversation, user: taker, previous: nil, waiting_since: 1.hour.ago).record
      described_class.new(conversation: conversation, user: taker, previous: taker, waiting_since: 1.hour.ago).record
    end.not_to change(Notification, :count)
    expect(conversation.messages.activity.where("content LIKE '%Bruno%Ana%'")).to be_empty
  end
end
