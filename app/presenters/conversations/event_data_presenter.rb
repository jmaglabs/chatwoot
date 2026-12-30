class Conversations::EventDataPresenter < SimpleDelegator
  def push_data
    {
      additional_attributes: additional_attributes,
      **push_reply_state,
      channel: inbox.try(:channel_type),
      contact_inbox: contact_inbox,
      id: display_id,
      inbox_id: inbox_id, group_chat: group_chat,
      messages: push_messages,
      labels: label_list,
      meta: push_meta,
      status: status, needs_person: needs_person?,
      custom_attributes: custom_attributes,
      snoozed_until: snoozed_until,
      unread_count: message_summary.unread_count,
      first_reply_created_at: first_reply_created_at,
      priority: priority,
      waiting_since: waiting_since.to_i, waiting_for_reply: waiting_for_reply?,
      **push_timestamps
    }
  end

  # Like #push_data but with message text normalized for external integrations (webhooks).
  def webhook_data
    push_data.except(:messaging_window, :needs_person, :waiting_for_reply).merge(
      account: account.webhook_data,
      messages: webhook_push_messages
    )
  end

  # The widget learns the conversation's id, inbox, read state and status, not the contact or the agents
  def widget_data
    {
      id: display_id,
      inbox_id: inbox_id,
      contact_last_seen_at: contact_last_seen_at.to_i,
      status: status,
      needs_person: needs_person?
    }
  end

  private

  # Pending with nothing answering the customer: only a person will.
  def needs_person?
    Conversations::PendingRule.needs_person?(__getobj__)
  end

  # The event carries only the last message: under an automatic notice, the
  # screen cannot tell if the customer waits.
  def waiting_for_reply?
    Conversations::WaitingForReply.waiting?(__getobj__, last_chat_message)
  end

  def last_chat_message
    messages.where(account_id: account_id).chat.last
  end

  def push_messages
    [last_chat_message&.push_event_data].compact
  end

  def webhook_push_messages
    [last_chat_message&.webhook_push_event_data].compact
  end

  def push_reply_state
    message_window = Conversations::MessageWindowService.new(__getobj__)
    state = { anonymous_caller: contact_inbox&.anonymous_caller?, can_reply: message_window.can_reply? }
    return state if message_window.whatsapp_window.blank?

    state.merge(messaging_window: message_window.whatsapp_window.payload)
  end

  def push_meta
    {
      sender: contact.push_event_data,
      assignee: assigned_entity&.push_event_data,
      assignee_type: assignee_type,
      team: team&.push_event_data,
      hmac_verified: contact_inbox&.hmac_verified,
      participant_ids: conversation_participants.pluck(:user_id),
      co_assignees: co_assignees.map(&:push_event_data),
      invited_people: invited_people.map(&:push_event_data)
    }
  end

  def push_timestamps
    {
      agent_last_seen_at: agent_last_seen_at.to_i,
      contact_last_seen_at: contact_last_seen_at.to_i,
      last_activity_at: last_activity_at.to_i,
      last_message_at: last_message_at&.to_f,
      timestamp: last_activity_at.to_i,
      created_at: created_at.to_i,
      updated_at: updated_at.to_f
    }
  end
end
