require 'rails_helper'

describe MessageReactions::SendService do
  let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:inbox) { channel.inbox }
  let(:account) { inbox.account }
  let(:contact_inbox) { create(:contact_inbox, inbox: inbox, contact: create(:contact, account: account), source_id: '5511999990000') }
  let(:conversation) do
    create(:conversation, account: account, inbox: inbox, contact: contact_inbox.contact, contact_inbox: contact_inbox, status: :resolved)
  end
  let!(:message) { create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :incoming, source_id: 'wamid.target') }
  let!(:user) { create(:user, account: account) }
  let(:service) { described_class.new(message: message, user: user) }
  let(:url) { "https://graph.facebook.com/v24.0/#{channel.provider_config['phone_number_id']}/messages" }

  def accept(id)
    stub_request(:post, url).to_return(status: 200, body: { messages: [{ id: id }] }.to_json, headers: { 'Content-Type' => 'application/json' })
  end

  def refuse(code)
    stub_request(:post, url).to_return(status: 400, body: { error: { code: code, message: 'raw Meta text' } }.to_json,
                                       headers: { 'Content-Type' => 'application/json' })
  end

  def emojis
    message.reactions.reset
    message.reactions_data.pluck(:emoji)
  end

  def expect_refusal(key, &)
    expect(&).to raise_error(MessageReactions::Refused, I18n.t("message_reactions.errors.#{key}", days: 30))
  end

  it 'sends exactly what Meta asks and keeps who reacted' do
    request = accept('wamid.1').with(body: {
                                       messaging_product: 'whatsapp', recipient_type: 'individual', to: '5511999990000',
                                       type: 'reaction', reaction: { message_id: 'wamid.target', emoji: '👍' }
                                     })
    service.react('👍')

    expect(request).to have_been_requested.once
    expect(message.reactions.first).to have_attributes(side: 'business', emoji: '👍', user: user, source_id: 'wamid.1', status: 'pending')
  end

  it 'names a customer without a phone number by the user id' do
    contact_inbox.update!(source_id: 'BR.13491208655302741918')
    request = accept('wamid.1').with(body: hash_including(recipient: 'BR.13491208655302741918', recipient_type: 'individual'))
    service.react('👍')

    expect(request).to have_been_requested.once
  end

  it 'changes and removes the reaction, always one' do
    accept('wamid.1')
    service.react('👍')
    accept('wamid.2')
    service.react('😂')
    expect(emojis).to eq(['😂'])

    removal = accept('wamid.3').with(body: hash_including(reaction: { message_id: 'wamid.target', emoji: '' }))
    service.remove
    expect(removal).to have_been_requested.once
    expect(emojis).to eq([])
    expect(MessageReaction.count).to eq(1)
  end

  it 'does not call Meta for the emoji already there or to remove what does not exist' do
    request = accept('wamid.1')
    service.remove
    2.times { service.react('👍') }

    expect(request).to have_been_requested.once
  end

  it 'sends nothing to a person in the blacklist, not even the removal' do
    request = accept('wamid.1')
    service.react('👍')
    ContactBlacklist.add!(contact_inbox.contact)
    reason = I18n.t('contact_blacklist.errors.message')

    expect { service.react('😂') }.to raise_error(MessageReactions::Refused, reason)
    expect { service.remove }.to raise_error(MessageReactions::Refused, reason)
    expect(request).to have_been_requested.once
    expect(emojis).to eq(['👍'])
  end

  it 'leaves the conversation as it was and starts nothing' do
    accept('wamid.1')
    allow(Rails.configuration.dispatcher).to receive(:dispatch)

    expect { service.react('👍') }.not_to(change { [Message.count, conversation.reload.attributes] })
    expect(Rails.configuration.dispatcher).to have_received(:dispatch).once
    expect(Rails.configuration.dispatcher).to have_received(:dispatch).with('message.reaction_updated', any_args)
  end

  it 'is an event that no bot, automation, macro, follow-up, survey or report listens to' do
    listeners = SyncDispatcher.new.listeners + AsyncDispatcher.new.listeners
    listening = listeners.select { |listener| listener.respond_to?(:message_reaction_updated) }

    expect(listening).to contain_exactly(ActionCableListener.instance, WebhookListener.instance)
  end

  describe 'refusals of Meta' do
    before do
      accept('wamid.1')
      service.react('👍')
    end

    it 'keeps the previous reaction and says the reason in simple words' do
      refuse(131_009)
      expect_refusal(:message_unavailable) { service.react('😂') }
      refuse(131_047)
      expect_refusal(:window_closed) { service.react('😂') }

      expect(emojis).to eq(['👍'])
    end

    it 'does not show the raw text of Meta for the other errors' do
      refuse(131_000)
      expect { service.react('😂') }.to raise_error(MessageReactions::Refused, I18n.t('whatsapp_meta_errors.generic_with_code', code: 131_000))
    end

    it 'treats a timeout as a refusal' do
      stub_request(:post, url).to_timeout
      expect { service.react('😂') }.to raise_error(MessageReactions::Refused, I18n.t('whatsapp_meta_errors.network'))
      expect(emojis).to eq(['👍'])
    end
  end

  describe 'what is refused before calling Meta' do
    it 'refuses text and more than one emoji' do
      ['', 'ok', '👍👍', '👍 ok', '7', '<b>'].each { |text| expect_refusal(:invalid_emoji) { service.react(text) } }
    end

    it 'takes skin tones, joined emojis, flags and keycaps' do
      accept('wamid.1')
      ['👍🏽', '👩‍👩‍👧', '🇧🇷', '❤️', '1️⃣', '🏴󠁧󠁢󠁥󠁮󠁧󠁿'].each do |emoji|
        service.react(emoji)
        expect(emojis).to eq([emoji])
      end
    end

    it 'refuses a message the company sent, a deleted one and one without the WhatsApp id' do
      message.update!(content_attributes: { deleted: true })
      expect_refusal(:deleted) { service.react('👍') }
      message.update!(content_attributes: {}, source_id: nil)
      expect_refusal(:not_incoming) { service.react('👍') }
      message.update!(source_id: 'wamid.target', message_type: :outgoing)
      expect_refusal(:not_incoming) { service.react('👍') }
    end

    it 'refuses a message of more than 30 days' do
      message.update!(created_at: 31.days.ago)
      expect_refusal(:too_old) { service.react('👍') }
    end

    it 'refuses outside the 24 hours' do
      message.update!(created_at: 25.hours.ago)
      expect_refusal(:window_closed) { service.react('👍') }
    end

    it 'refuses an inbox that has no reactions' do
      channel.update_columns(provider: 'default') # rubocop:disable Rails/SkipsModelValidations
      expect_refusal(:unsupported) { described_class.new(message: Message.find(message.id), user: user).react('👍') }
    end
  end
end
