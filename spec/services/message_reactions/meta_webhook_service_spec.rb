require 'rails_helper'

RSpec.describe MessageReactions::MetaWebhookService do
  let(:account) { create(:account) }

  def message_in(inbox)
    contact_inbox = create(:contact_inbox, inbox: inbox, contact: create(:contact, account: account), source_id: 'psid-test')
    conversation = create(:conversation, account: account, inbox: inbox, contact: contact_inbox.contact, contact_inbox: contact_inbox,
                                         status: :resolved)
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, source_id: 'mid.1')
  end

  def messaging(recipient, action, emoji: nil, mid: 'mid.1', at: Time.current)
    { sender: { id: 'psid-test' }, recipient: { id: recipient }, timestamp: (at.to_f * 1000).to_i,
      reaction: { mid: mid, action: action, reaction: 'love', emoji: emoji }.compact }
  end

  shared_examples 'the reactions of the customer' do
    it 'puts, changes and removes them without creating anything' do
      message
      travel_to(1.minute.ago) { deliver('react', emoji: '❤') }
      expect(reactions).to eq([{ side: 'customer', emoji: '❤️', user: nil }])

      expect { deliver('react', emoji: '😂') }.not_to change(Message, :count)
      expect(reactions.pluck(:emoji)).to eq(['😂'])
      travel_to(1.minute.from_now) { deliver('unreact') }
      expect(reactions).to eq([])
      expect(message.conversation.reload).to be_resolved
    end

    it 'ignores a repeated one, one without an emoji and one to a message that is not here' do
      message
      now = Time.current
      2.times { deliver('react', emoji: '👍', at: now) }
      deliver('react', at: 1.minute.from_now)
      expect(reactions.pluck(:emoji)).to eq(['👍'])
      expect { deliver('react', emoji: '👍', mid: 'mid.other') }.not_to change(MessageReaction, :count)
    end
  end

  def reactions
    message.reactions.reset
    message.reactions_data
  end

  context 'with Instagram' do
    let(:channel) { create(:channel_instagram, account: account, instagram_id: 'ig-test') }
    let(:message) { message_in(channel.inbox) }

    def deliver(action, **)
      Webhooks::InstagramEventsJob.perform_now([{ id: 'ig-test', messaging: [messaging('ig-test', action, **)] }.with_indifferent_access])
    end

    it_behaves_like 'the reactions of the customer'
  end

  context 'with Messenger' do
    let(:channel) { create(:channel_facebook_page, account: account, page_id: 'page-test') }
    let(:message) { message_in(channel.inbox) }

    before { stub_request(:post, /graph.facebook.com/) }

    def deliver(action, **)
      event = Facebook::Messenger::Incoming::MessageReaction.new(messaging('page-test', action, **).deep_stringify_keys)
      Webhooks::FacebookReactionJob.perform_now(event.to_json)
    end

    it_behaves_like 'the reactions of the customer'

    it 'only shows them: a Page can not send reactions' do
      expect(MessageReactions::Eligibility.inbox?(message.inbox)).to be(false)
    end
  end
end
