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
      messages.each do |type, minutes_ago, private = false, content_type = 'text'|
        create(:message, account: account, inbox: inbox, conversation: conversation, message_type: type,
                         private: private, content_type: content_type, created_at: minutes_ago.minutes.ago)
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

  it 'does not take an automatic notice for a reply, but takes the CSAT survey' do
    greeted = conversation_with([[:incoming, 30], [:template, 29], [:template, 28, false, 'input_email']])
    conversation_with([[:incoming, 30], [:template, 10, false, 'input_csat']])

    waiting_now = described_class.apply(Conversation.all)
    expect(waiting_now).to contain_exactly(waiting, noted, first_contact, greeted)
    expect(described_class.since(waiting_now.where(id: greeted.id))).to contain_exactly(30.minutes.ago)
  end

  it 'gives the same answer to Conversation.unattended, whatever first_reply_created_at and waiting_since say' do
    imported = conversation_with([[:incoming, 30], [:outgoing, 10]])
    imported.update_columns(first_reply_created_at: nil, waiting_since: 30.minutes.ago) # rubocop:disable Rails/SkipsModelValidations
    waiting.update_columns(first_reply_created_at: 1.hour.ago) # rubocop:disable Rails/SkipsModelValidations

    expect(Conversation.unattended).to contain_exactly(waiting, noted, first_contact)
    expect(Conversation.where(id: waiting.id).unattended).to contain_exactly(waiting)
  end

  it 'says the same in the live update of the screen, and stays out of the webhooks' do
    conversation_with([[:incoming, 30], [:template, 28, false, 'input_email']])
    conversation_with([[:incoming, 30], [:outgoing, 29], [:template, 28]])
    conversation_with([[:incoming, 30], [:template, 10, false, 'input_csat']])

    live = Conversation.all.select { |conversation| conversation.push_event_data[:waiting_for_reply] }
    expect(live).to match_array(Conversation.unattended)
    expect(live.size).to eq(4)
    expect(waiting.webhook_data).not_to have_key(:waiting_for_reply)
  end

  it 'starts the wait at the first customer message after the last public reply' do
    since = described_class.since(described_class.apply(Conversation.all))

    expect(since).to contain_exactly(40.minutes.ago, 30.minutes.ago, 50.minutes.ago)
  end
end
