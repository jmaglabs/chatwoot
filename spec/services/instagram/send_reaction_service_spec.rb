require 'rails_helper'

RSpec.describe Instagram::SendReactionService do
  let(:channel) { create(:channel_instagram) }
  let(:inbox) { channel.inbox }
  let(:contact_inbox) { create(:contact_inbox, inbox: inbox, contact: create(:contact, account: channel.account), source_id: 'igsid-test') }
  let(:conversation) do
    create(:conversation, account: channel.account, inbox: inbox, contact: contact_inbox.contact, contact_inbox: contact_inbox)
  end
  let(:message) { create(:message, conversation: conversation, account: channel.account, inbox: inbox, message_type: :incoming, source_id: 'mid.1') }
  let(:user) { create(:user, account: channel.account) }
  let(:service) { MessageReactions::SendService.new(message: message, user: user) }
  let(:url) { "#{channel.base_uri}/#{channel.instagram_id}/messages" }

  def answer(status: 200, **body)
    stub_request(:post, url).with(query: { access_token: channel.access_token })
                            .to_return(status: status, body: body.to_json, headers: { 'Content-Type' => 'application/json' })
  end

  def refusal(key)
    raise_error(MessageReactions::Refused, I18n.t("message_reactions.errors.#{key}", channel: 'Instagram'))
  end

  it 'reacts and removes the reaction, already confirmed: Instagram says nothing more about it' do
    react = answer(recipient_id: 'igsid-test')
            .with(body: { recipient: { id: 'igsid-test' }, sender_action: 'react', payload: { message_id: 'mid.1', reaction: '👍' } }.to_json)
    service.react('👍')
    expect(react).to have_been_requested.once
    expect(message.reactions.business.first).to have_attributes(emoji: '👍', user: user, status: 'sent')

    remove = answer(recipient_id: 'igsid-test')
             .with(body: { recipient: { id: 'igsid-test' }, sender_action: 'unreact', payload: { message_id: 'mid.1' } }.to_json)
    service.remove
    expect(remove).to have_been_requested.once
    expect(message.reactions.reset.business.first.emoji).to be_nil
  end

  it 'says the reason in simple words, never the text of Meta' do
    answer(status: 400, error: { code: 100, message: 'raw text' })
    expect { service.react('👍') }.to refusal(:refused)

    stub_request(:post, url).with(query: hash_including({})).to_timeout
    expect { service.react('👍') }.to refusal(:no_answer)
    expect(message.reactions_data).to eq([])
  end

  it 'counts an expired connection as the messages do' do
    answer(status: 401, error: { code: 190, message: 'raw text' })

    expect { service.react('👍') }.to refusal(:disconnected)
    expect(channel.authorization_error_count).to eq(1)
  end

  it 'follows the 24 hours of Instagram' do
    message.update!(created_at: 25.hours.ago)
    expect { service.react('👍') }.to refusal(:window_closed)
  end
end
