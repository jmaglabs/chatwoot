require 'rails_helper'

describe Whatsapp::IncomingReactionService do
  let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:inbox) { channel.inbox }
  let(:account) { inbox.account }
  let(:contact) { create(:contact, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact, status: :resolved) }
  let!(:message) { create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, source_id: 'wamid.target') }
  let(:now) { Time.zone.at(1_797_811_200) }
  let(:dispatcher) { Rails.configuration.dispatcher }

  let(:events) { [] }

  before { allow(dispatcher).to receive(:dispatch) { |name, _time, data| events << [name, data] } }

  after { Redis::Alfred.scan_each(match: 'MESSAGE_SOURCE_KEY::*') { |key| Redis::Alfred.delete(key) } }

  # The payload of the Meta documentation. Without emoji: the customer removed the reaction.
  def webhook(id:, at: now, target: 'wamid.target', **reaction)
    { metadata: { phone_number_id: '1' }, contacts: [{ profile: { name: 'Maria' }, wa_id: '5511999990000' }],
      messages: [{ from: '5511999990000', id: id, timestamp: at.to_i.to_s, type: 'reaction', reaction: { message_id: target, **reaction } }] }
  end

  def deliver(value, **)
    params = { object: 'whatsapp_business_account', entry: [{ changes: [{ field: 'messages', value: value }] }] }.with_indifferent_access
    Whatsapp::IncomingMessageWhatsappCloudService.new(inbox: inbox, params: params, **).perform
  end

  def deliver_status(id, status, errors: nil)
    deliver({ statuses: [{ id: id, status: status, timestamp: now.to_i.to_s, recipient_id: '5511999990000', errors: errors }.compact] })
  end

  def reactions
    message.reactions.reset
    message.reactions_data
  end

  # What was announced; anything else would be a side effect of the reaction.
  def announced
    expect(events.map(&:first).uniq - ['message.reaction_updated']).to eq([])
    events.map { |_name, data| data[:change] }
  end

  describe 'reactions of the customer' do
    it 'adds, changes and removes the reaction, always one per message' do
      deliver(webhook(id: 'wamid.1', emoji: '👍'))
      expect(reactions).to eq([{ side: 'customer', emoji: '👍', user: nil }])

      deliver(webhook(id: 'wamid.2', emoji: '❤️', at: now + 5))
      expect(reactions).to eq([{ side: 'customer', emoji: '❤️', user: nil }])

      deliver(webhook(id: 'wamid.3', at: now + 10))
      expect(reactions).to eq([])
      expect(MessageReaction.count).to eq(1)
      expect(announced.pluck('action', 'emoji', 'previous_emoji'))
        .to eq([['added', '👍', nil], ['changed', '❤️', '👍'], ['removed', nil, '❤️']])
    end

    it 'takes an empty emoji as a removal too' do
      deliver(webhook(id: 'wamid.1', emoji: '👍'))
      deliver(webhook(id: 'wamid.2', emoji: '', at: now + 1))

      expect(reactions).to eq([])
    end

    it 'creates nothing else and leaves the conversation as it was' do
      expect do
        deliver(webhook(id: 'wamid.1', emoji: '👍'))
      end.not_to(change { [Message.count, Conversation.count, Contact.count, WhatsappServiceWindowEvent.count, conversation.reload.attributes] })

      expect(announced.size).to eq(1)
    end

    it 'ignores a repeated webhook' do
      2.times { deliver(webhook(id: 'wamid.1', emoji: '👍')) }

      expect(reactions.size).to eq(1)
      expect(announced.size).to eq(1)
    end

    it 'does not bring back a reaction changed in the same second when its webhook repeats' do
      deliver(webhook(id: 'wamid.1', emoji: '👍'))
      deliver(webhook(id: 'wamid.2', emoji: '😂'))
      deliver(webhook(id: 'wamid.1', emoji: '👍'))

      expect(reactions.pluck(:emoji)).to eq(['😂'])
    end

    it 'keeps the newest one when the webhooks come out of order, the removal included' do
      deliver(webhook(id: 'wamid.2', at: now + 10))
      deliver(webhook(id: 'wamid.1', emoji: '👍'))

      expect(reactions).to eq([])
      expect(announced).to eq([])
    end

    it 'ignores a reaction to a message it does not have, or of another inbox' do
      other = create(:message, source_id: 'wamid.other')
      deliver(webhook(id: 'wamid.1', emoji: '👍', target: 'wamid.unknown'))
      deliver(webhook(id: 'wamid.2', emoji: '👍', target: other.source_id))

      expect(MessageReaction.count).to eq(0)
    end

    it 'ignores a blocked contact' do
      contact.update!(blocked: true)
      deliver(webhook(id: 'wamid.1', emoji: '👍'))

      expect(MessageReaction.count).to eq(0)
    end

    it 'lets a retry record the reaction when the first attempt fails' do
      allow(MessageReaction).to receive(:find_or_create_by!).and_raise(ActiveRecord::ConnectionFailed).once
      expect { deliver(webhook(id: 'wamid.1', emoji: '👍')) }.to raise_error(ActiveRecord::ConnectionFailed)

      allow(MessageReaction).to receive(:find_or_create_by!).and_call_original
      deliver(webhook(id: 'wamid.1', emoji: '👍'))
      expect(reactions.size).to eq(1)
    end
  end

  it 'records what the company reacts in the WhatsApp Business app, without an author' do
    value = webhook(id: 'wamid.echo', emoji: '🙏')
    deliver(value.except(:messages).merge(message_echoes: value[:messages]), outgoing_echo: true)

    expect(reactions).to eq([{ side: 'business', emoji: '🙏', user: nil }])
  end

  describe 'status of a reaction sent from here' do
    let!(:user) { create(:user, account: account, display_name: 'Ana') }
    let(:recorder) { MessageReactions::Recorder.new(message: message, side: :business) }

    before { events.clear }

    def react(emoji, id)
      recorder.send_out(emoji: emoji, user: user) { id }
    end

    it 'confirms the one Meta sent' do
      react('👍', 'wamid.mine')
      deliver_status('wamid.mine', 'sent')

      expect(message.reactions.business.first).to have_attributes(status: 'sent', confirmed_emoji: '👍', confirmed_user: user)
      expect(announced.size).to eq(1)
    end

    it 'takes back the one Meta could not deliver and says why, in the language of the account' do
      account.update!(locale: 'pt_BR')
      react('👍', 'wamid.mine')
      deliver_status('wamid.mine', 'failed', errors: [{ code: 131_009, title: 'Parameter value is not valid' }])

      expect(reactions).to eq([])
      expect(announced.last).to include('action' => 'removed', 'previous_emoji' => '👍', 'status' => 'failed', 'user_id' => user.id,
                                        'error' => I18n.t('message_reactions.errors.message_unavailable', locale: :pt_BR))
    end

    it 'goes back to the last one the customer has' do
      react('👍', 'wamid.a')
      deliver_status('wamid.a', 'sent')
      react('😂', 'wamid.b')
      deliver_status('wamid.b', 'failed', errors: [{ code: 131_009 }])
      deliver_status('wamid.b', 'sent')

      expect(reactions).to eq([{ side: 'business', emoji: '👍', user: { id: user.id, name: 'Ana' } }])
    end

    it 'ignores the status of a reaction already changed and of an id it does not have' do
      react('👍', 'wamid.a')
      react('😂', 'wamid.b')
      deliver_status('wamid.a', 'failed', errors: [{ code: 131_009 }])
      deliver_status('wamid.unknown', 'failed')

      expect(reactions.pluck(:emoji)).to eq(['😂'])
    end
  end
end
