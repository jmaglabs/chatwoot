require 'rails_helper'

RSpec.describe Crm::Ai::ReadingSample do
  let(:account) { create(:account) }

  def conversation_of(*messages)
    conversation = create(:conversation, account: account)
    messages.each do |message|
      create(:message, conversation: conversation, account: account, inbox: conversation.inbox, message_type: :outgoing, **message)
    end
    conversation
  end

  it 'measures what a reading sends of each conversation, apart when the customer never wrote' do
    conversation_of({ message_type: :incoming, content: 'a' * 40 }, { content: 'b' * 20 }, { content: 'secret', private: true })
    conversation_of({ content: 'c' * 5_000 })

    sample = described_class.new(account.conversations)

    expect(sample).to have_attributes(size: 2, no_customer: 1, rated_share: 0.5)
    expect(sample.average(true)).to eq(chars: 60.0, messages: 2.0)
    expect(sample.average(false)).to eq(chars: Crm::Ai::SelfLearning::MESSAGE_CHARS.to_f, messages: 1.0)
  end

  it 'takes a part of many conversations, but counts all of them' do
    stub_const("#{described_class}::SIZE", 2)
    5.times { |index| conversation_of({ content: 'a' * 10, message_type: index == 4 ? :incoming : :outgoing }) }

    sample = described_class.new(account.conversations.order(:id).limit(4))

    expect(sample).to have_attributes(size: 4, no_customer: 4, rated_share: 0.0)
    expect(sample.average(false)).to eq(chars: 10.0, messages: 1.0)
  end

  it 'is a typical conversation without any' do
    expect(described_class.new(Conversation.none)).to have_attributes(size: 0, no_customer: 0, rated_share: 1.0)
    expect(described_class.new(Conversation.none).average(true)).to eq(described_class::TYPICAL)
  end
end
