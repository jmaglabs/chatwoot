import types from '../../../mutation-types';
import { mutations } from '../../notifications/mutations';

describe('#mutations', () => {
  describe('#SET_NOTIFICATIONS_UI_FLAG', () => {
    it('set notification ui flag', () => {
      const state = { uiFlags: { isFetching: true } };
      mutations[types.SET_NOTIFICATIONS_UI_FLAG](state, { isFetching: false });
      expect(state.uiFlags).toEqual({ isFetching: false });
    });
  });

  describe('#CLEAR_NOTIFICATIONS', () => {
    it('clear notifications', () => {
      const state = {
        records: { 1: { id: 1 } },
        uiFlags: { isAllNotificationsLoaded: true },
      };
      mutations[types.CLEAR_NOTIFICATIONS](state);
      expect(state.records).toEqual({});
    });
  });

  describe('#SET_NOTIFICATIONS_META', () => {
    it('set notifications meta data', () => {
      const state = { meta: {} };
      mutations[types.SET_NOTIFICATIONS_META](state, {
        count: 3,
        current_page: 1,
        unread_count: 2,
      });
      expect(state.meta).toEqual({
        count: 3,
        currentPage: 1,
        unreadCount: 2,
      });
    });
  });

  describe('#SET_NOTIFICATIONS_UNREAD_COUNT', () => {
    it('set notifications unread count', () => {
      const state = { meta: { unreadCount: 4 } };
      mutations[types.SET_NOTIFICATIONS_UNREAD_COUNT](state, 3);
      expect(state.meta).toEqual({ unreadCount: 3 });
    });

    it('set notifications unread count to 0 if invalid', () => {
      const state = { meta: { unreadCount: 4 } };
      mutations[types.SET_NOTIFICATIONS_UNREAD_COUNT](state, -1);
      expect(state.meta).toEqual({ unreadCount: 0 });
    });
  });

  describe('#SET_NOTIFICATIONS', () => {
    it('set notifications', () => {
      const state = { records: {} };
      mutations[types.SET_NOTIFICATIONS](state, [
        { id: 1, primary_actor_id: 1 },
        { id: 2, primary_actor_id: 2 },
        { id: 3, primary_actor_id: 3 },
        { id: 4, primary_actor_id: 4 },
      ]);
      expect(state.records).toEqual({
        1: { id: 1, primary_actor_id: 1 },
        2: { id: 2, primary_actor_id: 2 },
        3: { id: 3, primary_actor_id: 3 },
        4: { id: 4, primary_actor_id: 4 },
      });
    });
  });
  describe('#UPDATE_NOTIFICATION', () => {
    it('update notifications ', () => {
      const state = {
        records: {
          1: { id: 1, primary_actor_id: 1 },
        },
      };
      mutations[types.READ_NOTIFICATION](state, {
        id: 1,
        read_at: true,
      });
      expect(state.records).toEqual({
        1: { id: 1, primary_actor_id: 1, read_at: true },
      });
    });
  });
  describe('#UPDATE_ALL_NOTIFICATIONS', () => {
    it('update all notifications ', () => {
      const state = {
        records: {
          1: { id: 1, primary_actor_id: 1 },
          2: { id: 2, primary_actor_id: 2 },
        },
      };
      mutations[types.UPDATE_ALL_NOTIFICATIONS](state);
      expect(state.records).toEqual({
        1: { id: 1, primary_actor_id: 1, read_at: true },
        2: { id: 2, primary_actor_id: 2, read_at: true },
      });
    });
  });

  describe('#ADD_NOTIFICATION', () => {
    it('add notification', () => {
      const state = {
        meta: { unreadCount: 4, count: 231 },
        records: {
          1: { id: 1, primary_actor_id: 1 },
          2: { id: 2, primary_actor_id: 2 },
        },
      };
      const data = {
        notification: { id: 3, primary_actor_id: 3 },
        unread_count: 5,
        count: 232,
      };
      mutations[types.ADD_NOTIFICATION](state, data);
      expect(state.records).toEqual({
        1: { id: 1, primary_actor_id: 1 },
        2: { id: 2, primary_actor_id: 2 },
        3: { id: 3, primary_actor_id: 3 },
      });
      expect(state.meta.unreadCount).toEqual(5);
      expect(state.meta.count).toEqual(232);
    });
  });

  describe('#DELETE_NOTIFICATION', () => {
    it('delete notification', () => {
      const state = {
        meta: { unreadCount: 4, count: 231 },
        records: {
          1: { id: 1, primary_actor_id: 1 },
          2: { id: 2, primary_actor_id: 2 },
        },
      };
      const data = {
        notification: { id: 1, primary_actor_id: 1 },
        unread_count: 5,
        count: 232,
      };
      mutations[types.DELETE_NOTIFICATION](state, data);
      expect(state.records).toEqual({
        2: { id: 2, primary_actor_id: 2 },
      });
      expect(state.meta.unreadCount).toEqual(5);
      expect(state.meta.count).toEqual(232);
    });
  });

  describe('#SET_ALL_NOTIFICATIONS_LOADED', () => {
    it('set all notifications loaded', () => {
      const state = { uiFlags: { isAllNotificationsLoaded: false } };
      mutations[types.SET_ALL_NOTIFICATIONS_LOADED](state);
      expect(state.uiFlags).toEqual({ isAllNotificationsLoaded: true });
    });
  });

  describe('#DELETE_READ_NOTIFICATIONS', () => {
    it('delete read notifications', () => {
      const state = {
        records: {
          1: { id: 1, primary_actor_id: 1, read_at: true },
          2: { id: 2, primary_actor_id: 2 },
        },
      };
      mutations[types.DELETE_READ_NOTIFICATIONS](state);
      expect(state.records).toEqual({
        2: { id: 2, primary_actor_id: 2 },
      });
    });
  });

  describe('#DELETE_ALL_NOTIFICATIONS', () => {
    it('delete all notifications', () => {
      const state = {
        records: {
          1: { id: 1, primary_actor_id: 1, read_at: true },
          2: { id: 2, primary_actor_id: 2 },
        },
      };
      mutations[types.DELETE_ALL_NOTIFICATIONS](state);
      expect(state.records).toEqual({});
    });
  });

  describe('#BULK_UPDATE_NOTIFICATIONS', () => {
    const buildState = () => ({
      meta: { count: 3 },
      records: {
        1: { id: 1, read_at: null },
        2: { id: 2, read_at: 1700000000 },
        3: { id: 3, read_at: null },
      },
    });

    it('marks the notifications as read', () => {
      const state = buildState();
      mutations[types.BULK_UPDATE_NOTIFICATIONS](state, {
        ids: [1, 3, 99],
        action: 'read',
      });
      expect(state.records[1].read_at).toBeTruthy();
      expect(state.records[3].read_at).toBeTruthy();
      expect(state.records[99]).toBeUndefined();
    });

    it('marks the notifications as unread', () => {
      const state = buildState();
      mutations[types.BULK_UPDATE_NOTIFICATIONS](state, {
        ids: [2],
        action: 'unread',
      });
      expect(state.records[2].read_at).toBeNull();
    });

    it('removes deleted notifications and lowers the count', () => {
      const state = buildState();
      mutations[types.BULK_UPDATE_NOTIFICATIONS](state, {
        ids: [1, 2],
        action: 'delete',
      });
      expect(Object.keys(state.records)).toEqual(['3']);
      expect(state.meta.count).toBe(1);
    });
  });
});
