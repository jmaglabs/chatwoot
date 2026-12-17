import { routes } from '../routes';

vi.mock('../InboxList.vue', () => ({ default: { name: 'InboxList' } }));

describe('Caixa de Entrada routes', () => {
  const byName = name => routes.find(route => route.name === name);

  it('shows only the list, with no conversation inside it', () => {
    const list = byName('inbox_view');
    expect(list.component.name).toBe('InboxList');
    expect(list.children).toBeUndefined();
  });

  it('sends old links to the conversation screen', () => {
    const legacy = byName('inbox_view_conversation');
    expect(
      legacy.redirect({
        params: { accountId: '1', type: 'conversation', id: '11' },
      })
    ).toEqual({
      name: 'inbox_conversation',
      params: { accountId: '1', conversation_id: '11' },
    });
  });
});
