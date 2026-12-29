import { getters } from '../../contactConversations';

describe('#getters', () => {
  it('getContactConversation', () => {
    const state = {
      records: { 1: [{ id: 1, contact_id: 1, message: 'Hello' }] },
    };
    expect(getters.getContactConversation(state)(1)).toEqual([
      { id: 1, contact_id: 1, message: 'Hello' },
    ]);
  });

  it('lists the conversations by number, the highest first, whatever their dates', () => {
    const records = [
      { id: 7, created_at: 300 },
      { id: 120, created_at: 100 },
      { id: 33, created_at: 200 },
    ];
    const state = { records: { 1: records } };

    const ids = list => list.map(({ id }) => id);
    expect(ids(getters.getContactConversation(state)(1))).toEqual([120, 33, 7]);
    expect(ids(getters.getAllConversationsByContactId(state)(1))).toEqual([
      120, 33, 7,
    ]);
    expect(ids(records)).toEqual([7, 120, 33]);
    expect(getters.getContactConversation(state)(2)).toEqual([]);
  });

  it('getConversationNeighbours', () => {
    const state = { neighbours: { 13: [{ id: 11 }, { id: 13 }] } };
    expect(getters.getConversationNeighbours(state)(13)).toEqual([
      { id: 11 },
      { id: 13 },
    ]);
    expect(getters.getConversationNeighbours(state)(99)).toEqual([]);
  });

  it('getUIFlags', () => {
    const state = {
      uiFlags: {
        isFetching: true,
      },
    };
    expect(getters.getUIFlags(state)).toEqual({
      isFetching: true,
    });
  });
});
