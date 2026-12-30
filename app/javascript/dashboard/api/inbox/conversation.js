/* global axios */
import ApiClient from '../ApiClient';

class ConversationApi extends ApiClient {
  constructor() {
    super('conversations', { accountScoped: true });
  }

  get(
    {
      inboxId,
      status,
      assigneeType,
      page,
      labels,
      teamId,
      conversationType,
      sortBy,
      updatedWithin,
      channelScope,
      unreadOnly,
    },
    options = {}
  ) {
    return axios.get(this.url, {
      signal: options.signal,
      params: {
        inbox_id: inboxId,
        team_id: teamId,
        status,
        assignee_type: assigneeType,
        page,
        labels,
        conversation_type: conversationType,
        sort_by: sortBy,
        updated_within: updatedWithin,
        ...(channelScope && { channel_scope: channelScope }),
        ...(unreadOnly && { unread_only: true }),
      },
    });
  }

  filter(payload, options = {}) {
    return axios.post(`${this.url}/filter`, payload.queryData, {
      signal: options.signal,
      params: {
        page: payload.page,
        sort_by: payload.sortBy,
        ...(payload.channelScope && { channel_scope: payload.channelScope }),
        ...(payload.unreadOnly && { unread_only: true }),
      },
    });
  }

  // "Selecionar todas": the ids of the whole list, not only the loaded pages.
  selection({
    inboxId,
    status,
    assigneeType,
    labels,
    teamId,
    conversationType,
    channelScope,
    unreadOnly,
  }) {
    return axios.get(`${this.url}/selection`, {
      params: {
        inbox_id: inboxId,
        team_id: teamId,
        status,
        assignee_type: assigneeType,
        labels,
        conversation_type: conversationType,
        ...(channelScope && { channel_scope: channelScope }),
        ...(unreadOnly && { unread_only: true }),
      },
    });
  }

  filterSelection(payload) {
    return axios.post(`${this.url}/filter_selection`, payload.queryData, {
      params: {
        ...(payload.channelScope && { channel_scope: payload.channelScope }),
        ...(payload.unreadOnly && { unread_only: true }),
      },
    });
  }

  search({ q }) {
    return axios.get(`${this.url}/search`, {
      params: {
        q,
        page: 1,
      },
    });
  }

  toggleStatus({ conversationId, status, snoozedUntil = null }) {
    return axios.post(`${this.url}/${conversationId}/toggle_status`, {
      status,
      snoozed_until: snoozedUntil,
    });
  }

  togglePriority({ conversationId, priority }) {
    return axios.post(`${this.url}/${conversationId}/toggle_priority`, {
      priority,
    });
  }

  assignAgent({ conversationId, agentId, assigneeType }) {
    return axios.post(`${this.url}/${conversationId}/assignments`, {
      assignee_id: agentId,
      assignee_type: assigneeType,
    });
  }

  // "Também atendem": who answers the conversation next to its assignee.
  updateCoAssignees({ conversationId, userIds }) {
    return axios.patch(`${this.url}/${conversationId}/co_assignees`, {
      user_ids: userIds,
    });
  }

  // Who answers it, with "Só o atribuído responde". All answer with the conversation.
  transferAttendance({ conversationId, assigneeId, teamId, note }) {
    return axios.post(`${this.url}/${conversationId}/attendance/transfer`, {
      assignee_id: assigneeId || undefined,
      team_id: teamId || undefined,
      note: note || undefined,
    });
  }

  inviteToAttendance({ conversationId, userIds, note }) {
    return axios.post(`${this.url}/${conversationId}/attendance/invite`, {
      user_ids: userIds,
      note: note || undefined,
    });
  }

  // A guest, or an invitation still open.
  removeFromAttendance({ conversationId, userId }) {
    return axios.post(`${this.url}/${conversationId}/attendance/remove`, {
      user_id: userId,
    });
  }

  leaveAttendance({ conversationId }) {
    return axios.post(`${this.url}/${conversationId}/attendance/leave`);
  }

  assignTeam({ conversationId, teamId }) {
    const params = { team_id: teamId };
    return axios.post(`${this.url}/${conversationId}/assignments`, params);
  }

  markMessageRead({ id }) {
    return axios.post(`${this.url}/${id}/update_last_seen`);
  }

  markMessagesUnread({ id }) {
    return axios.post(`${this.url}/${id}/unread`);
  }

  toggleTyping({ conversationId, status, isPrivate }) {
    return axios.post(`${this.url}/${conversationId}/toggle_typing_status`, {
      typing_status: status,
      is_private: isPrivate,
    });
  }

  mute(conversationId) {
    return axios.post(`${this.url}/${conversationId}/mute`);
  }

  unmute(conversationId) {
    return axios.post(`${this.url}/${conversationId}/unmute`);
  }

  meta({
    inboxId,
    status,
    assigneeType,
    labels,
    teamId,
    conversationType,
    channelScope,
    unreadOnly,
  }) {
    return axios.get(`${this.url}/meta`, {
      params: {
        inbox_id: inboxId,
        status,
        assignee_type: assigneeType,
        labels,
        team_id: teamId,
        conversation_type: conversationType,
        ...(channelScope && { channel_scope: channelScope }),
        ...(unreadOnly && { unread_only: true }),
      },
    });
  }

  sendEmailTranscript({ conversationId, email }) {
    return axios.post(`${this.url}/${conversationId}/transcript`, { email });
  }

  getContactInfoRequestAvailability(conversationId, { signal } = {}) {
    return axios.get(`${this.url}/${conversationId}/contact_info_request`, {
      signal,
    });
  }

  requestContactInfo(conversationId) {
    return axios.post(`${this.url}/${conversationId}/contact_info_request`);
  }

  updateCustomAttributes({ conversationId, customAttributes, merge }) {
    return axios.post(`${this.url}/${conversationId}/custom_attributes`, {
      custom_attributes: customAttributes,
      ...(merge === undefined ? {} : { merge }),
    });
  }

  fetchParticipants(conversationId) {
    return axios.get(`${this.url}/${conversationId}/participants`);
  }

  updateParticipants({ conversationId, userIds }) {
    return axios.patch(`${this.url}/${conversationId}/participants`, {
      user_ids: userIds,
    });
  }

  getAllAttachments(conversationId) {
    return axios.get(`${this.url}/${conversationId}/attachments`);
  }

  getInboxAssistant(conversationId) {
    return axios.get(`${this.url}/${conversationId}/inbox_assistant`);
  }

  delete(conversationId) {
    return axios.delete(`${this.url}/${conversationId}`);
  }
}

export default new ConversationApi();
