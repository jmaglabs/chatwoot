require 'rails_helper'

RSpec.describe Conversations::WaitingForReply do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:now) { Time.utc(2026, 12, 17, 15) }
  let!(:waiting) { conversation_with([[:incoming, 90], [:outgoing, 60], [:incoming, 40], [:incoming, 20], [:activity, 5]]) }
  let!(:noted) { conversation_with([[:incoming, 30], [:outgoing, 10, true]]) }
  let!(:first_contact) { conversation_with([[:incoming, 50]]) }

  around { |example| travel_to(now) { example.run } }

  def conversation_with(messages)
    create(:conversation, account: account, inbox: inbox).tap do |conversation|
      messages.each do |type, minutes_ago, private = false|
        create(:message, account: account, inbox: inbox, conversation: conversation, message_type: type,
                         private: private, created_at: minutes_ago.minutes.ago)
      end
      # Imported threads have no waiting_since: the answer comes from the messages.
      conversation.update_columns(waiting_since: nil) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  before do
    conversation_with([[:incoming, 30], [:outgoing, 10]])
    conversation_with([[:template, 10]])
    conversation_with([])
  end

  it 'keeps the conversations whose last public message is from the customer' do
    expect(described_class.apply(Conversation.all)).to contain_exactly(waiting, noted, first_contact)
  end

  it 'starts the wait at the first customer message after the last public reply' do
    since = described_class.since(described_class.apply(Conversation.all))

    expect(since).to contain_exactly(40.minutes.ago, 30.minutes.ago, 50.minutes.ago)
  end
end
