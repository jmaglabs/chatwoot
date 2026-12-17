/* global axios */
import ApiClient from './ApiClient';

// "Today" of the follow-ups and the hours of the charts follow the user's
// clock, not the server's.
const browserTimezone = () => {
  try {
    return Intl.DateTimeFormat().resolvedOptions().timeZone || undefined;
  } catch {
    return undefined;
  }
};

class NotificationsAPI extends ApiClient {
  constructor() {
    super('notifications', { accountScoped: true });
  }

  get({
    page,
    status,
    type,
    sortOrder,
    channel,
    inboxId,
    reasons = [],
    assignedToMe = false,
  }) {
    const includesFilter = [status, type].filter(value => !!value);
    // Filters of the Caixa de Entrada: only the ones in use reach the server.
    const filters = {
      channel: channel || undefined,
      inbox_id: inboxId || undefined,
      reasons: reasons.length ? reasons : undefined,
      assigned_to_me: assignedToMe || undefined,
    };

    return axios.get(this.url, {
      params: {
        page,
        sort_order: sortOrder,
        includes: includesFilter,
        timezone: browserTimezone(),
        ...filters,
      },
    });
  }

  // Numbers of the panel at the top of the Caixa de Entrada.
  getSummary() {
    return axios.get(`${this.url}/summary`, {
      params: { timezone: browserTimezone() },
    });
  }

  getNotifications(contactId) {
    return axios.get(`${this.url}/${contactId}/notifications`);
  }

  getUnreadCount() {
    return axios.get(`${this.url}/unread_count`);
  }

  read(primaryActorType, primaryActorId) {
    return axios.post(`${this.url}/read_all`, {
      primary_actor_type: primaryActorType,
      primary_actor_id: primaryActorId,
    });
  }

  unRead(id) {
    return axios.post(`${this.url}/${id}/unread`);
  }

  readAll() {
    return axios.post(`${this.url}/read_all`);
  }

  delete(id) {
    return axios.delete(`${this.url}/${id}`);
  }

  deleteAll({ type = 'all' }) {
    return axios.post(`${this.url}/destroy_all`, {
      type,
    });
  }

  // action: 'read' | 'unread' | 'delete'; up to 100 ids per request.
  bulkUpdate({ ids, action }) {
    return axios.post(`${this.url}/bulk_update`, { ids, bulk_action: action });
  }

  snooze({ id, snoozedUntil = null }) {
    return axios.post(`${this.url}/${id}/snooze`, {
      snoozed_until: snoozedUntil,
    });
  }
}

export default new NotificationsAPI();
