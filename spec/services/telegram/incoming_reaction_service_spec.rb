require 'rails_helper'

RSpec.describe Telegram::IncomingReactionService do
  let(:channel) { create(:channel_telegram) }
  let(:inbox) { channel.inbox }
  let!(:message) { message_of('4242') }

  def message_of(chat_id)
    contact_inbox = create(:contact_inbox, inbox: inbox, contact: create(:contact, account: channel.account), source_id: chat_id)
    conversation = create(:conversation, account: channel.account, inbox: inbox, contact: contact_inbox.contact, contact_inbox: contact_inbox)
    create(:message, conversation: conversation, account: channel.account, inbox: inbox, message_type: :outgoing, source_id: '77')
  end

  def deliver(update_id, new_reaction, chat: { id: 4242, type: 'private' }, message_id: 77)
    reaction = { chat: chat, user: { id: 4242 }, message_id: message_id, date: Time.current.to_i, old_reaction: [], new_reaction: new_reaction }
    Webhooks::TelegramEventsJob.perform_now({ bot_token: channel.bot_token, telegram: { update_id: update_id, message_reaction: reaction } }
      .with_indifferent_access)
  end

  def reactions(target = message)
    target.reactions.reset
    target.reactions_data
  end

  it 'puts, changes and removes the one of the customer without creating anything' do
    other = message_of('5151')
    expect do
      deliver(1, [{ type: 'emoji', emoji: '❤' }])
      expect(reactions).to eq([{ side: 'customer', emoji: '❤️', user: nil }])
      deliver(2, [{ type: 'emoji', emoji: '👍' }])
      expect(reactions.pluck(:emoji)).to eq(['👍'])
      deliver(3, [])
      expect(reactions).to eq([])
      deliver(1, [{ type: 'emoji', emoji: '❤' }])
      expect(reactions).to eq([])
    end.not_to change(Message, :count)
    expect(reactions(other)).to eq([])
  end

  it 'ignores groups and messages it does not have' do
    expect do
      deliver(1, [{ type: 'emoji', emoji: '👍' }], chat: { id: 4242, type: 'group' })
      deliver(2, [{ type: 'emoji', emoji: '👍' }], message_id: 78)
    end.not_to change(MessageReaction, :count)
  end

  it 'asks Telegram for the reactions along with all it already used' do
    new_channel = Channel::Telegram.new(account: channel.account, bot_token: '1234:test')
    stub_request(:post, %r{\Ahttps://api\.telegram\.org/bot1234:test/deleteWebhook})
    request = stub_request(:post, %r{\Ahttps://api\.telegram\.org/bot1234:test/setWebhook}).with do |sent|
      JSON.parse(Rack::Utils.parse_nested_query(sent.body)['allowed_updates']) ==
        %w[message edited_message callback_query business_message edited_business_message message_reaction]
    end
    new_channel.send(:setup_telegram_webhook)

    expect(request).to have_been_requested.once
  end
end
