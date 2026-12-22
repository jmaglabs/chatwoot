require 'rails_helper'

RSpec.describe Telegram::SendReactionService do
  let(:channel) { create(:channel_telegram) }
  let(:inbox) { channel.inbox }
  let(:contact_inbox) { create(:contact_inbox, inbox: inbox, contact: create(:contact, account: channel.account), source_id: '4242') }
  let(:conversation) do
    create(:conversation, account: channel.account, inbox: inbox, contact: contact_inbox.contact, contact_inbox: contact_inbox,
                          additional_attributes: { 'chat_id' => 4242 })
  end
  let(:message) { create(:message, conversation: conversation, account: channel.account, inbox: inbox, message_type: :incoming, source_id: '77') }
  let(:user) { create(:user, account: channel.account) }
  let(:service) { MessageReactions::SendService.new(message: message, user: user) }
  let(:url) { "https://api.telegram.org/bot#{channel.bot_token}/setMessageReaction" }

  def answer(status: 200)
    stub_request(:post, url).to_return(status: status, body: { ok: status == 200, description: 'raw text' }.to_json)
  end

  def refusal(key)
    raise_error(MessageReactions::Refused, I18n.t("message_reactions.errors.#{key}", channel: 'Telegram'))
  end

  it 'reacts and removes the reaction, already confirmed' do
    react = answer.with(body: { chat_id: '4242', message_id: '77', reaction: [{ type: 'emoji', emoji: '❤' }] }.to_json)
    service.react('❤️')
    expect(react).to have_been_requested.once
    expect(message.reactions.business.first).to have_attributes(emoji: '❤️', user: user, status: 'sent')

    remove = answer.with(body: { chat_id: '4242', message_id: '77', reaction: [] }.to_json)
    service.remove
    expect(remove).to have_been_requested.once
    expect(message.reactions.reset.business.first.emoji).to be_nil
  end

  it 'takes every emoji of Telegram, written the way the screen shows it, and no other' do
    answer
    limits = MessageReactions::Eligibility.limits(inbox)
    expect(limits).to eq(max_age_days: nil, emojis: limits[:emojis])
    expect(limits[:emojis]).to include('❤️', '👍', '⚡').and(all(satisfy { |emoji| MessageReactions::Emoji.valid?(emoji) }))

    expect { service.react('🚀') }.to refusal(:emoji_not_taken)
  end

  it 'reacts to an old message: Telegram has no limit for it' do
    message.update!(created_at: 60.days.ago)
    request = answer
    service.react('👍')
    expect(request).to have_been_requested.once
  end

  it 'says the reason in simple words' do
    answer(status: 400)
    expect { service.react('👍') }.to refusal(:refused)
    stub_request(:post, url).to_timeout
    expect { service.react('👍') }.to refusal(:no_answer)
  end

  it 'does not react in the chats of a business account, where the bot can not' do
    conversation.update!(additional_attributes: { 'chat_id' => 4242, 'business_connection_id' => 'b1' })
    expect { service.react('👍') }.to refusal(:unsupported)
  end
end
