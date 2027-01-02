require 'rails_helper'

RSpec.describe RoomChannel do
  let!(:contact_inbox) { create(:contact_inbox) }
  let!(:account) { create(:account) }
  let!(:user) { create(:user, account: account) }

  before do
    stub_connection
  end

  it 'subscribes to a stream when pubsub_token is provided' do
    subscribe(pubsub_token: contact_inbox.pubsub_token)
    expect(subscription).to be_confirmed
    expect(subscription).to have_stream_for(contact_inbox.pubsub_token)
  end

  it 'subscribes to a stream when pubsub_token is provided for user' do
    subscribe(user_id: user.id, pubsub_token: user.pubsub_token, account_id: account.id)
    expect(subscription).to be_confirmed
    expect(subscription).to have_stream_for(user.pubsub_token)
    expect(subscription).to have_stream_for("account_#{account.id}")
    expect(subscription).to have_stream_for(described_class.account_user_stream(account.id, user.id))
  end

  it 'leaves the stream of the whole account, which carries the contacts, out for a person without the Chat' do
    user.account_users.find_by(account: account).update!(systems: %w[social])

    subscribe(user_id: user.id, pubsub_token: user.pubsub_token, account_id: account.id)

    expect(subscription).to be_confirmed
    expect(subscription).to have_stream_for(user.pubsub_token)
    expect(subscription).not_to have_stream_for("account_#{account.id}")
    expect(subscription).to have_stream_for(described_class.account_user_stream(account.id, user.id))
  end

  describe 'stream of the person in the account' do
    let(:handlers) { {} }
    let(:closed_with) { [] }

    before do
      allow(described_class).to receive(:new).and_wrap_original do |original, *args|
        original.call(*args).tap do |channel|
          allow(channel).to receive(:stream_from) { |broadcasting, &handler| handlers[broadcasting] = handler }
        end
      end
      closed = closed_with
      connection.define_singleton_method(:close) { |**options| closed << options }
      subscribe(user_id: user.id, pubsub_token: user.pubsub_token, account_id: account.id)
    end

    def receive_event(event)
      handlers.fetch(described_class.account_user_stream(account.id, user.id)).call(event.to_json)
    end

    it 'closes the connection once the user is removed from the account' do
      receive_event(event: 'account_user.removed')

      expect(closed_with).to eq([{ reason: 'unauthorized' }])
      expect(transmissions).to be_empty
    end

    it 'tells the open screens to reload and closes the connection when the systems of the person change' do
      receive_event(event: AccountUser::ACCESS_CHANGED_EVENT, data: { account_id: account.id })

      expect(transmissions).to eq([{ 'event' => 'account_user.access_changed', 'data' => { 'account_id' => account.id } }])
      expect(closed_with).to eq([{ reason: 'unauthorized' }])
    end
  end

  it 'does not subscribe a user to an account they no longer belong to' do
    user.account_users.find_by(account: account).destroy!

    expect { subscribe(user_id: user.id, pubsub_token: user.pubsub_token, account_id: account.id) }
      .to raise_error(ActiveRecord::RecordNotFound)
  end

  it 'sends the agent their work preferences with presence' do
    user.account_users.find_by(account: account).update!(accepts_calls: false)

    expect { subscribe(user_id: user.id, pubsub_token: user.pubsub_token, account_id: account.id) }
      .to have_broadcasted_to(user.pubsub_token).with(
        hash_including(data: hash_including(work_preferences: { 'accepts_conversations' => true, 'accepts_calls' => false }))
      )
  end

  it 'sends the contacts who are online only to a person with the Chat' do
    contact = create(:contact, account: account)
    OnlineStatusTracker.update_presence(account.id, 'Contact', contact.id)

    expect { subscribe(user_id: user.id, pubsub_token: user.pubsub_token, account_id: account.id) }
      .to have_broadcasted_to(user.pubsub_token).with(hash_including(data: hash_including(contacts: { contact.id.to_s => 'online' })))

    unsubscribe
    user.account_users.find_by(account: account).update!(systems: %w[social])

    expect { subscribe(user_id: user.id, pubsub_token: user.pubsub_token, account_id: account.id) }
      .to have_broadcasted_to(user.pubsub_token).with(hash_including(data: hash_including(contacts: {})))
  end

  it 'does not send work preferences to a contact' do
    expect { subscribe(pubsub_token: contact_inbox.pubsub_token) }
      .to have_broadcasted_to(contact_inbox.pubsub_token).with(hash_including(data: hash_excluding(:work_preferences)))
  end

  describe '#viewing' do
    let(:inbox) { create(:inbox, account: account) }
    let(:conversation) { create(:conversation, account: account, inbox: inbox) }

    before { create(:inbox_member, inbox: inbox, user: user) }

    it 'marks the agent as viewing the conversation and clears it when the cable closes' do
      subscribe(user_id: user.id, pubsub_token: user.pubsub_token, account_id: account.id)

      perform :viewing, conversation_id: conversation.display_id, initial: true
      expect(Conversations::ViewerTracker.viewer_ids(conversation)).to eq([user.id])

      unsubscribe
      expect(Conversations::ViewerTracker.viewer_ids(conversation)).to be_empty
    end

    it 'does not mark a person without the Chat' do
      user.account_users.find_by(account: account).update!(systems: %w[social])
      subscribe(user_id: user.id, pubsub_token: user.pubsub_token, account_id: account.id)

      perform :viewing, conversation_id: conversation.display_id, initial: true

      expect(Conversations::ViewerTracker.viewer_ids(conversation)).to be_empty
    end

    it 'ignores a contact' do
      subscribe(pubsub_token: contact_inbox.pubsub_token)

      perform :viewing, conversation_id: contact_inbox.contact.conversations.first&.display_id
      expect(subscription).to be_confirmed
    end
  end
end
