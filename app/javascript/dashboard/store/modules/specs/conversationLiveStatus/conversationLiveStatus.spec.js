import { createStore } from 'vuex';
import conversationLiveStatus, {
  getters,
  mutations,
} from '../../conversationLiveStatus';

const buildStore = () =>
  createStore({
    modules: {
      conversationLiveStatus: {
        ...conversationLiveStatus,
        state: { viewers: {}, aiActivity: {} },
      },
    },
  });

describe('conversationLiveStatus store', () => {
  it('keeps the viewers per conversation', async () => {
    const store = buildStore();
    await store.dispatch('conversationLiveStatus/setViewers', {
      conversationId: 4,
      viewers: [{ id: 8, name: 'Ana' }],
    });

    expect(store.getters['conversationLiveStatus/getViewers'](4)).toEqual([
      { id: 8, name: 'Ana' },
    ]);
    expect(
      store.getters['conversationLiveStatus/getViewers']('4')
    ).toHaveLength(1);
    expect(store.getters['conversationLiveStatus/getViewers'](5)).toEqual([]);
  });

  it('sets and clears the AI activity', async () => {
    const store = buildStore();
    const activity = { state: 'typing', expires_at: 1766188830 };
    await store.dispatch('conversationLiveStatus/setAiActivity', {
      conversationId: 4,
      activity,
    });
    expect(store.getters['conversationLiveStatus/getAiActivity'](4)).toEqual(
      activity
    );

    await store.dispatch('conversationLiveStatus/setAiActivity', {
      conversationId: 4,
      activity: null,
    });
    expect(store.getters['conversationLiveStatus/getAiActivity'](4)).toBeNull();
  });

  it('treats missing viewers as an empty list', () => {
    const state = { viewers: {}, aiActivity: {} };
    mutations.SET_CONVERSATION_VIEWERS(state, {
      conversationId: 1,
      viewers: null,
    });
    expect(getters.getViewers(state)(1)).toEqual([]);
  });
});
