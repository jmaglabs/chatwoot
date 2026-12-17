import notificationsAPI from '../notifications';
import ApiClient from '../ApiClient';

describe('#NotificationAPI', () => {
  it('creates correct instance', () => {
    expect(notificationsAPI).toBeInstanceOf(ApiClient);
    expect(notificationsAPI).toHaveProperty('get');
    expect(notificationsAPI).toHaveProperty('getNotifications');
    expect(notificationsAPI).toHaveProperty('getUnreadCount');
    expect(notificationsAPI).toHaveProperty('read');
    expect(notificationsAPI).toHaveProperty('readAll');
  });
  describe('API calls', () => {
    const originalAxios = window.axios;
    const axiosMock = {
      post: vi.fn(() => Promise.resolve()),
      get: vi.fn(() => Promise.resolve()),
      patch: vi.fn(() => Promise.resolve()),
      delete: vi.fn(() => Promise.resolve()),
    };

    beforeEach(() => {
      window.axios = axiosMock;
    });

    afterEach(() => {
      window.axios = originalAxios;
    });

    describe('#getSummary', () => {
      it('asks for the panel numbers in the time zone of the browser', () => {
        notificationsAPI.getSummary();
        expect(axiosMock.get).toHaveBeenCalledWith(
          '/api/v1/notifications/summary',
          { params: { timezone: expect.any(String) } }
        );
      });
    });

    describe('#get', () => {
      it('generates the API call if both params are available', () => {
        notificationsAPI.get({
          page: 1,
          status: 'snoozed',
          type: 'read',
          sortOrder: 'desc',
        });
        expect(axiosMock.get).toHaveBeenCalledWith('/api/v1/notifications', {
          params: {
            page: 1,
            sort_order: 'desc',
            includes: ['snoozed', 'read'],
            timezone: expect.any(String),
          },
        });
      });

      it('generates the API call if one of the params are available', () => {
        notificationsAPI.get({
          page: 1,
          type: 'read',
          sortOrder: 'desc',
        });
        expect(axiosMock.get).toHaveBeenCalledWith('/api/v1/notifications', {
          params: {
            page: 1,
            sort_order: 'desc',
            includes: ['read'],
            timezone: expect.any(String),
          },
        });
      });

      it('sends the filters of the Caixa de Entrada only when in use', () => {
        notificationsAPI.get({
          page: 2,
          type: 'read',
          sortOrder: 'desc',
          channel: 'email',
          inboxId: 7,
          reasons: ['mention', 'ai_handoff'],
          assignedToMe: true,
        });
        const { params } = axiosMock.get.mock.calls.at(-1)[1];
        expect(params).toEqual({
          page: 2,
          sort_order: 'desc',
          includes: ['read'],
          timezone: expect.any(String),
          channel: 'email',
          inbox_id: 7,
          reasons: ['mention', 'ai_handoff'],
          assigned_to_me: true,
        });

        notificationsAPI.get({ page: 1, reasons: [], assignedToMe: false });
        const { params: empty } = axiosMock.get.mock.calls.at(-1)[1];
        expect(
          Object.keys(empty).filter(key => empty[key] !== undefined)
        ).toEqual(['page', 'includes', 'timezone']);
      });
    });

    it('#getNotifications', () => {
      notificationsAPI.getNotifications(1);
      expect(axiosMock.get).toHaveBeenCalledWith(
        '/api/v1/notifications/1/notifications'
      );
    });

    it('#getUnreadCount', () => {
      notificationsAPI.getUnreadCount();
      expect(axiosMock.get).toHaveBeenCalledWith(
        '/api/v1/notifications/unread_count'
      );
    });

    it('#read', () => {
      notificationsAPI.read(48670, 'Conversation');
      expect(axiosMock.post).toHaveBeenCalledWith(
        '/api/v1/notifications/read_all',
        {
          primary_actor_id: 'Conversation',
          primary_actor_type: 48670,
        }
      );
    });

    it('#readAll', () => {
      notificationsAPI.readAll();
      expect(axiosMock.post).toHaveBeenCalledWith(
        '/api/v1/notifications/read_all'
      );
    });

    it('#snooze', () => {
      notificationsAPI.snooze({ id: 1, snoozedUntil: 12332211 });
      expect(axiosMock.post).toHaveBeenCalledWith(
        '/api/v1/notifications/1/snooze',
        {
          snoozed_until: 12332211,
        }
      );
    });

    it('#delete', () => {
      notificationsAPI.delete(1);
      expect(axiosMock.delete).toHaveBeenCalledWith('/api/v1/notifications/1');
    });

    it('#bulkUpdate', () => {
      notificationsAPI.bulkUpdate({ ids: [1, 2], action: 'read' });
      expect(axiosMock.post).toHaveBeenCalledWith(
        '/api/v1/notifications/bulk_update',
        { ids: [1, 2], bulk_action: 'read' }
      );
    });

    it('#deleteAll', () => {
      notificationsAPI.deleteAll({ type: 'all' });
      expect(axiosMock.post).toHaveBeenCalledWith(
        '/api/v1/notifications/destroy_all',
        {
          type: 'all',
        }
      );
    });
  });
});
