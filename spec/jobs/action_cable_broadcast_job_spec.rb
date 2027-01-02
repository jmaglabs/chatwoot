require 'rails_helper'

RSpec.describe ActionCableBroadcastJob do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:stale_data) { { id: conversation.display_id, account_id: account.id, status: 'open' } }

  before do
    conversation.update!(status: :resolved)
    allow(ActionCable.server).to receive(:broadcast)
  end

  it 'does not log job arguments' do
    expect(described_class.log_arguments?).to be(false)
  end

  it 'refreshes a conversation event with the full payload for agents and the widget payload for widget sessions' do
    described_class.perform_now(['agent-token'], Events::Types::CONVERSATION_STATUS_CHANGED, stale_data,
                                widget_members: ['widget-token'], widget_data: stale_data)

    expect(ActionCable.server).to have_received(:broadcast).with(
      'agent-token',
      { event: Events::Types::CONVERSATION_STATUS_CHANGED, data: conversation.reload.push_event_data.merge(account_id: account.id) }
    )
    expect(ActionCable.server).to have_received(:broadcast).with(
      'widget-token',
      { event: Events::Types::CONVERSATION_STATUS_CHANGED, data: conversation.reload.widget_push_event_data.merge(account_id: account.id) }
    )
  end

  it 'sends the prebuilt payloads for events that are not refreshed' do
    widget_data = { id: 1, account_id: account.id }
    described_class.perform_now(['agent-token'], Events::Types::MESSAGE_CREATED, { id: 1, content: 'hi', account_id: account.id },
                                widget_members: ['widget-token'], widget_data: widget_data)

    expect(ActionCable.server).to have_received(:broadcast).with(
      'agent-token', { event: Events::Types::MESSAGE_CREATED, data: { id: 1, content: 'hi', account_id: account.id } }
    )
    expect(ActionCable.server).to have_received(:broadcast).with(
      'widget-token', { event: Events::Types::MESSAGE_CREATED, data: widget_data }
    )
  end

  it 'sends widget sessions their payload when there are no agent members' do
    described_class.perform_now([], Events::Types::CONVERSATION_STATUS_CHANGED, stale_data,
                                widget_members: ['widget-token'], widget_data: stale_data)

    expect(ActionCable.server).to have_received(:broadcast).once.with(
      'widget-token',
      { event: Events::Types::CONVERSATION_STATUS_CHANGED, data: conversation.reload.widget_push_event_data.merge(account_id: account.id) }
    )
  end

  describe 'systems of the people (AccountSystems)' do
    let(:admin) { create(:user, account: account, role: :administrator) }
    let(:chat_only) { person(%w[chat]) }
    let(:social_only) { person(%w[social]) }
    let(:tokens) { [admin, chat_only, social_only].map(&:pubsub_token) + ['contact-token', "account_#{account.id}"] }

    def person(systems)
      create(:user, account: account, role: :agent).tap { |user| user.account_users.find_by(account: account).update!(systems: systems) }
    end

    # Who gets the event. The people are created first: giving them their systems is an event too.
    def receivers(event_name, members = tokens)
      received = []
      allow(ActionCable.server).to receive(:broadcast) { |token, _payload| received << token }
      described_class.perform_now(members, event_name, { id: 1, account_id: account.id })
      received
    end

    it 'does not send a Chat event to a person without the Chat' do
      expect(receivers(Events::Types::MESSAGE_CREATED)).to eq(tokens - [social_only.pubsub_token])
    end

    it 'does not send a Social media event to a person without Social media' do
      expect(receivers(InstagramComment::CABLE_EVENT)).to eq(tokens - [chat_only.pubsub_token])
    end

    it 'sends everyone what every system needs' do
      expect(receivers(Events::Types::ACCOUNT_CACHE_INVALIDATED)).to eq(tokens)
    end

    it 'sends nothing when no one with the system is left' do
      expect(receivers(Events::Types::MESSAGE_CREATED, [social_only.pubsub_token])).to eq([])
    end
  end
end
