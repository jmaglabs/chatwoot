# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Conversations::EventDataPresenter do
  let(:presenter) { described_class.new(conversation) }
  let(:conversation) { create(:conversation) }

  describe '#push_data' do
    let(:expected_data) do
      {
        additional_attributes: {},
        meta: {
          sender: conversation.contact.push_event_data,
          assignee: conversation.assigned_entity&.push_event_data,
          assignee_type: conversation.assignee_type,
          team: conversation.team&.push_event_data,
          hmac_verified: conversation.contact_inbox.hmac_verified,
          participant_ids: [],
          co_assignees: [],
          invited_people: []
        },
        id: conversation.display_id,
        messages: [],
        labels: [],
        inbox_id: conversation.inbox_id,
        status: conversation.status,
        contact_inbox: conversation.contact_inbox,
        can_reply: conversation.can_reply?,
        channel: conversation.inbox.channel_type,
        timestamp: conversation.last_activity_at.to_i,
        snoozed_until: conversation.snoozed_until,
        custom_attributes: conversation.custom_attributes,
        first_reply_created_at: nil,
        last_message_at: nil,
        contact_last_seen_at: conversation.contact_last_seen_at.to_i,
        agent_last_seen_at: conversation.agent_last_seen_at.to_i,
        created_at: conversation.created_at.to_i,
        updated_at: conversation.updated_at.to_f,
        waiting_since: conversation.waiting_since.to_i,
        priority: nil,
        unread_count: 0
      }
    end

    it 'returns push event payload' do
      # the exceptions are the values that would be added in enterprise edition.
      expect(presenter.push_data.except(:applied_sla, :sla_events)).to include(expected_data)
    end

    it 'lists the users participating in the conversation' do
      agent = create(:user, account: conversation.account, role: :agent)
      create(:inbox_member, user: agent, inbox: conversation.inbox)
      create(:conversation_participant, conversation: conversation, account: conversation.account, user: agent)

      expect(presenter.push_data[:meta][:participant_ids]).to eq([agent.id])
    end
  end

  describe 'messaging window' do
    let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
    let(:conversation) do
      create(:conversation, account: channel.account, inbox: channel.inbox,
                            contact_inbox: create(:contact_inbox, inbox: channel.inbox, source_id: '5511900000001'))
    end

    it 'tells the screen until when a WhatsApp conversation takes free messages' do
      create(:message, conversation: conversation, account: conversation.account, inbox: conversation.inbox, message_type: :incoming,
                       created_at: 2.hours.ago)

      data = presenter.push_data
      expect(data[:can_reply]).to be(true)
      expect(data[:messaging_window]).to include(status: 'open', expires_at: be_within(5).of(22.hours.from_now.to_i), show_info: true)
    end

    it 'stays out of the webhooks' do
      expect(presenter.push_data).to have_key(:messaging_window)
      expect(presenter.webhook_data).not_to have_key(:messaging_window)
    end

    it 'does not exist in other channels' do
      expect(described_class.new(create(:conversation)).push_data).not_to have_key(:messaging_window)
    end
  end

  describe '#widget_data' do
    it 'returns only the conversation id and state' do
      expect(presenter.widget_data).to eq(
        id: conversation.display_id,
        inbox_id: conversation.inbox_id,
        contact_last_seen_at: conversation.contact_last_seen_at.to_i,
        status: conversation.status,
        needs_person: false
      )
    end
  end

  describe 'needs_person' do
    let(:account) { create(:account, new_conversations_pending: true) }
    let(:conversation) { create(:conversation, account: account, inbox: create(:inbox, account: account), assignee: nil) }

    it 'says nothing answers the pending conversation until a person takes it' do
      expect(presenter.push_data[:needs_person]).to be(true)
      expect(presenter.widget_data[:needs_person]).to be(true)

      conversation.status = :open
      expect(presenter.push_data[:needs_person]).to be(false)
    end

    it 'stays out of the webhooks' do
      expect(presenter.webhook_data).not_to have_key(:needs_person)
    end
  end

  describe '#webhook_data' do
    it 'includes account details for webhook consumers' do
      expect(presenter.webhook_data[:account]).to eq(conversation.account.webhook_data)
    end

    it 'normalizes hard-break backslashes in message content' do
      message = create(:message, conversation: conversation, account: conversation.account,
                                 message_type: :outgoing, content: "Hello\\\nWorld")
      data = presenter.webhook_data
      webhook_message = data[:messages].first

      expect(webhook_message).to be_present
      expect(webhook_message[:content]).to eq("Hello\nWorld")
      expect(webhook_message[:id]).to eq(message.id)
    end

    it 'preserves normal newlines in message content' do
      create(:message, conversation: conversation, account: conversation.account,
                       message_type: :outgoing, content: "Line one\n\nLine two")
      webhook_message = presenter.webhook_data[:messages].first

      expect(webhook_message[:content]).to eq("Line one\n\nLine two")
    end

    it 'returns empty messages when conversation has no chat messages' do
      expect(presenter.webhook_data[:messages]).to eq([])
    end
  end
end
