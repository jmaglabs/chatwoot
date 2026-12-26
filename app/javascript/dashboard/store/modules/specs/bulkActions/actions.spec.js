import axios from 'axios';
import { actions, BULK_BATCH_SIZE } from '../../bulkActions';
import * as types from '../../../mutation-types';
import payload from './fixtures';
const commit = vi.fn();
global.axios = axios;
vi.mock('axios');

describe('#actions', () => {
  describe('#create', () => {
    it('sends correct actions if API is success', async () => {
      axios.post.mockResolvedValue({ data: payload });
      await actions.process({ commit }, payload);
      expect(commit.mock.calls).toEqual([
        [types.default.SET_BULK_ACTIONS_FLAG, { isUpdating: true }],
        [types.default.SET_BULK_ACTIONS_FLAG, { isUpdating: false }],
      ]);
    });
    it('sends correct actions if API is error', async () => {
      axios.post.mockRejectedValue({ message: 'Incorrect header' });
      await expect(actions.process({ commit })).rejects.toThrow(Error);
      expect(commit.mock.calls).toEqual([
        [types.default.SET_BULK_ACTIONS_FLAG, { isUpdating: true }],
        [types.default.SET_BULK_ACTIONS_FLAG, { isUpdating: false }],
      ]);
    });
  });
  describe('#process in parts', () => {
    it('sends a big selection in parts and shows how far it got', async () => {
      axios.post.mockResolvedValue({ data: {} });
      axios.post.mockClear();
      const ids = Array.from(
        { length: BULK_BATCH_SIZE * 2 + 3 },
        (_, i) => i + 1
      );
      await actions.process(
        { commit },
        { type: 'Conversation', ids, fields: { status: 'resolved' } }
      );
      expect(axios.post).toHaveBeenCalledTimes(3);
      expect(axios.post.mock.calls[2][1]).toEqual({
        type: 'Conversation',
        ids: [ids.length - 2, ids.length - 1, ids.length],
        fields: { status: 'resolved' },
      });
      expect(commit.mock.calls).toEqual([
        [types.default.SET_BULK_ACTIONS_FLAG, { isUpdating: true }],
        [types.default.SET_BULK_PROGRESS, { done: 0, total: ids.length }],
        [
          types.default.SET_BULK_PROGRESS,
          { done: BULK_BATCH_SIZE, total: ids.length },
        ],
        [
          types.default.SET_BULK_PROGRESS,
          { done: BULK_BATCH_SIZE * 2, total: ids.length },
        ],
        [
          types.default.SET_BULK_PROGRESS,
          { done: ids.length, total: ids.length },
        ],
        [types.default.SET_BULK_ACTIONS_FLAG, { isUpdating: false }],
        [types.default.SET_BULK_PROGRESS, null],
      ]);
    });
  });
  describe('#process outcome', () => {
    it('adds up what each part changed and refused', async () => {
      axios.post
        .mockResolvedValueOnce({
          data: { updated: 248, refused: { take_before_snooze: 2 } },
        })
        .mockResolvedValueOnce({
          data: {
            updated: 1,
            refused: { take_before_snooze: 1, no_access: 1 },
          },
        });
      const ids = Array.from({ length: BULK_BATCH_SIZE + 3 }, (_, i) => i + 1);
      const outcome = await actions.process(
        { commit },
        { type: 'Conversation', ids, fields: { status: 'snoozed' } }
      );
      expect(outcome).toEqual({
        updated: 249,
        refused: { take_before_snooze: 3, no_access: 1 },
      });
    });
  });
  describe('#selectWholeList', () => {
    it('selects the ids of the whole list and keeps its size', async () => {
      await actions.selectWholeList(
        { commit },
        { ids: [4, 5], count: 2, truncated: false, limit: 10000 }
      );
      expect(commit.mock.calls).toEqual([
        [types.default.SET_SELECTED_CONVERSATION_IDS, [4, 5]],
        [
          types.default.SET_BULK_WHOLE_LIST,
          { count: 2, truncated: false, limit: 10000 },
        ],
      ]);
    });
  });
  describe('#setSelectedConversationIds', () => {
    it('sends correct actions if API is success', async () => {
      await actions.setSelectedConversationIds({ commit }, payload.ids);
      expect(commit.mock.calls).toEqual([
        [types.default.SET_SELECTED_CONVERSATION_IDS, payload.ids],
      ]);
    });
  });
  describe('#removeSelectedConversationIds', () => {
    it('sends correct actions if API is success', async () => {
      await actions.removeSelectedConversationIds({ commit }, payload.ids);
      expect(commit.mock.calls).toEqual([
        [types.default.REMOVE_SELECTED_CONVERSATION_IDS, payload.ids],
      ]);
    });
  });
  describe('#clearSelectedConversationIds', () => {
    it('sends correct actions if API is success', async () => {
      await actions.clearSelectedConversationIds({ commit });
      expect(commit.mock.calls).toEqual([
        [types.default.CLEAR_SELECTED_CONVERSATION_IDS],
      ]);
    });
  });
});
