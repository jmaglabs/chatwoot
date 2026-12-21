require 'rails_helper'

describe 'message.reaction_updated listeners' do # rubocop:disable RSpec/DescribeClass
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let!(:admin) { create(:user, account: account, role: :administrator) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:message) { create(:message, account: account, inbox: inbox, conversation: conversation, source_id: 'wamid.target', content: 'Oi') }
  let(:change) do
    { 'action' => 'changed', 'emoji' => '😂', 'previous_emoji' => '👍', 'side' => 'business', 'status' => 'pending', 'error' => nil,
      'source_id' => 'wamid.reaction', 'user_id' => agent.id, 'reacted_at' => '2026-12-21T12:00:00Z' }
  end

  before { create(:inbox_member, inbox: inbox, user: agent) }

  def event(extra = {})
    Events::Base.new('message.reaction_updated', Time.zone.now, message: message, change: change.merge(extra))
  end

  describe WebhookListener do
    let!(:webhook) { create(:webhook, account: account, url: 'https://example.com/reactions', subscriptions: %w[message_reaction_updated]) }

    before { create(:webhook, account: account, url: 'https://example.com/other', subscriptions: %w[message_created message_updated]) }

    def payload_for(event)
      payload = nil
      allow(WebhookJob).to receive(:perform_later) { |_url, body, *| payload = body }
      described_class.instance.message_reaction_updated(event)
      payload
    end

    it 'tells the subscribed webhooks what changed, in which message and by whom' do
      expect(WebhookJob).to receive(:perform_later).with(
        webhook.url,
        {
          event: 'message_reaction_updated', action: 'changed', emoji: '😂', previous_emoji: '👍', status: 'pending', error: nil,
          source_id: 'wamid.reaction', reacted_at: '2026-12-21T12:00:00Z',
          reacted_by: { type: 'user', id: agent.id, name: agent.available_name },
          message: { id: message.id, content: 'Oi', content_type: 'text', message_type: message.message_type, source_id: 'wamid.target',
                     created_at: message.created_at },
          conversation: conversation.webhook_data, inbox: inbox.webhook_data, account: account.webhook_data
        },
        :account_webhook, secret: webhook.secret, delivery_id: instance_of(String)
      ).once

      described_class.instance.message_reaction_updated(event)
    end

    it 'names the customer, or an app outside of here' do
      expect(payload_for(event('side' => 'customer', 'user_id' => nil))[:reacted_by])
        .to eq(type: 'contact', id: conversation.contact.id, name: conversation.contact.name)
      expect(payload_for(event('user_id' => nil))[:reacted_by]).to eq(type: 'external', id: nil, name: nil)
    end

    it 'is off until the account turns it on' do
      webhook.destroy!
      expect(WebhookJob).not_to receive(:perform_later)

      described_class.instance.message_reaction_updated(event)
      expect(build(:webhook, account: account, subscriptions: %w[message_reaction_updated])).to be_valid
    end
  end

  describe ActionCableListener do
    it 'updates the open screens of the team, never the customer' do
      create(:message_reaction, message: message, side: :business, user: agent, emoji: '😂')
      message.reactions.reset

      expect { described_class.instance.message_reaction_updated(event) }.to have_enqueued_job(ActionCableBroadcastJob).once.with(
        a_collection_containing_exactly(agent.pubsub_token, admin.pubsub_token), 'message.reaction_updated',
        { account_id: account.id, conversation_id: conversation.display_id, message_id: message.id,
          reactions: [{ side: 'business', emoji: '😂', user: { id: agent.id, name: agent.available_name } }] }
      )
    end

    it 'tells the one who reacted that it did not get there' do
      expect { described_class.instance.message_reaction_updated(event('status' => 'failed', 'error' => 'motivo')) }
        .to have_enqueued_job(ActionCableBroadcastJob).with(anything, anything, hash_including(failure: { user_id: agent.id, text: 'motivo' }))
    end
  end
end
