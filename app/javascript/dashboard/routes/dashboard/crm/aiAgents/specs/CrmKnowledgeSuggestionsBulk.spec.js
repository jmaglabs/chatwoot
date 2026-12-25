import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import CrmKnowledgeSuggestionsAPI from 'dashboard/api/crmKnowledgeSuggestions';
import CrmKnowledgeSuggestions from '../components/CrmKnowledgeSuggestions.vue';

withFullI18n('pt_BR');

const mocks = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin: { value: true } }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ accountScopedRoute: name => ({ name }) }),
}));
vi.mock('dashboard/api/crmKnowledgeSuggestions', () => ({
  default: {
    get: vi.fn(),
    getMore: vi.fn(),
    bulkReview: vi.fn(),
    approve: vi.fn(),
    reject: vi.fn(),
  },
}));
// The real dialog uses <dialog>.showModal().
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    props: ['title', 'description', 'confirmButtonLabel'],
    emits: ['confirm'],
    data: () => ({ isOpen: false }),
    methods: {
      open() {
        this.isOpen = true;
      },
      close() {
        this.isOpen = false;
      },
    },
    template: `<div v-if="isOpen" data-testid="dialog"><h2>{{ title }}</h2><p>{{ description }}</p><button type="button" data-testid="dialog-confirm" @click="$emit('confirm')">{{ confirmButtonLabel }}</button></div>`,
  },
}));

const suggestion = id => ({
  id,
  kind: 'knowledge',
  title: `Artigo ${id}`,
  content: 'Até 30 dias com a nota.',
  status: 'pending',
  created_at: 1797465600,
});
const suggestions = ids => ids.map(suggestion);
const reviewed = (ids, status = 'approved') =>
  ids.map(id => ({ ...suggestion(id), status }));
const queue = (ids, pending = ids.length) =>
  CrmKnowledgeSuggestionsAPI.get.mockResolvedValue({
    data: { payload: suggestions(ids), history: [], meta: { pending } },
  });
const answer = (payload, pending, extra = {}) => ({
  data: {
    payload,
    failed: [],
    knowledge_items: [],
    meta: { pending },
    ...extra,
  },
});

const find = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);
const rows = wrapper => wrapper.findAll('[data-testid="suggestion-row"]');
const check = async (wrapper, index, value = true) => {
  await wrapper
    .findAll('[data-testid="suggestion-select"] input')
    [index].setValue(value);
};
const checkAll = wrapper =>
  wrapper.get('[data-testid="suggestions-select-all"] input').setValue(true);
const confirm = async (wrapper, action) => {
  await find(wrapper, `suggestions-bulk-${action}`).trigger('click');
  await find(wrapper, 'dialog-confirm').trigger('click');
  await flushPromises();
};
const mountQueue = async () => {
  const wrapper = mount(CrmKnowledgeSuggestions, {
    global: { stubs: { Spinner: true, RouterLink: RouterLinkStub } },
  });
  await flushPromises();
  return wrapper;
};

describe('CrmKnowledgeSuggestions, several at once (pt-BR)', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    queue([3, 2, 1]);
  });

  it('approves the selected ones only after the confirmation', async () => {
    CrmKnowledgeSuggestionsAPI.bulkReview.mockResolvedValue(
      answer(reviewed([3, 1]), 1, { knowledge_items: [{ id: 70 }, { id: 71 }] })
    );
    const wrapper = await mountQueue();
    expect(find(wrapper, 'suggestions-waiting').text()).toBe(
      '3 sugestões esperando'
    );
    expect(find(wrapper, 'suggestions-bulk-actions').exists()).toBe(false);

    await check(wrapper, 0);
    await check(wrapper, 2);
    expect(find(wrapper, 'suggestions-bulk-actions').text()).toContain(
      '2 selecionadas'
    );
    await find(wrapper, 'suggestions-bulk-approve').trigger('click');
    expect(find(wrapper, 'dialog').text()).toContain('Aprovar 2 sugestões?');
    expect(CrmKnowledgeSuggestionsAPI.bulkReview).not.toHaveBeenCalled();
    await find(wrapper, 'dialog-confirm').trigger('click');
    await flushPromises();

    expect(CrmKnowledgeSuggestionsAPI.bulkReview).toHaveBeenCalledWith(
      'approve',
      [3, 1]
    );
    expect(rows(wrapper)).toHaveLength(1);
    expect(wrapper.emitted('approved').map(([item]) => item.id)).toEqual([
      70, 71,
    ]);
    expect(mocks.alert).toHaveBeenCalledWith('2 sugestões aprovadas.');
    expect(find(wrapper, 'suggestions-waiting').text()).toBe(
      '1 sugestão esperando'
    );
    expect(find(wrapper, 'suggestions-bulk-actions').exists()).toBe(false);
  });

  it('keeps what could not be reviewed, with the reason and still selected', async () => {
    CrmKnowledgeSuggestionsAPI.bulkReview.mockResolvedValue(
      answer(reviewed([3], 'rejected'), 1, {
        failed: [
          { id: 2, message: 'Limite atingido.', gone: false },
          { id: 1, message: 'Já revisada.', gone: true },
        ],
      })
    );
    const wrapper = await mountQueue();
    await checkAll(wrapper);
    await confirm(wrapper, 'reject');

    expect(rows(wrapper)).toHaveLength(1);
    expect(find(wrapper, 'suggestion-failure').text()).toContain(
      'Limite atingido.'
    );
    expect(find(wrapper, 'suggestions-bulk-actions').text()).toContain(
      '1 selecionada'
    );
    expect(mocks.alert).toHaveBeenCalledWith(
      '1 sugestão rejeitada. 1 não pôde ser revisada e continua aqui, com o motivo. 1 já tinha saído da fila.'
    );
  });

  it('sends blocks of 25 and keeps what was done when a later one breaks', async () => {
    const ids = Array.from({ length: 30 }, (_, index) => 30 - index);
    queue(ids);
    CrmKnowledgeSuggestionsAPI.bulkReview
      .mockResolvedValueOnce(answer(reviewed(ids.slice(0, 25)), 5))
      .mockRejectedValueOnce(new Error('down'));
    const wrapper = await mountQueue();
    await checkAll(wrapper);
    await confirm(wrapper, 'approve');

    expect(
      CrmKnowledgeSuggestionsAPI.bulkReview.mock.calls.map(
        ([, block]) => block.length
      )
    ).toEqual([25, 5]);
    expect(rows(wrapper)).toHaveLength(5);
    expect(mocks.alert.mock.calls[0][0]).toContain('25 sugestões aprovadas.');
    expect(find(wrapper, 'suggestions-bulk-actions').text()).toContain(
      '5 selecionadas'
    );
  });

  it('shows the progress and locks the queue while it reviews', async () => {
    let finish;
    CrmKnowledgeSuggestionsAPI.bulkReview.mockReturnValue(
      new Promise(resolve => {
        finish = resolve;
      })
    );
    const wrapper = await mountQueue();
    await checkAll(wrapper);
    await confirm(wrapper, 'approve');

    expect(find(wrapper, 'suggestions-bulk-progress').text()).toBe(
      'Revisando: 0 de 3'
    );
    await find(wrapper, 'suggestion-reject').trigger('click');
    expect(CrmKnowledgeSuggestionsAPI.reject).not.toHaveBeenCalled();
    finish(answer(reviewed([3, 2, 1]), 0));
    await flushPromises();
    expect(find(wrapper, 'suggestions-empty').exists()).toBe(true);
  });

  it('loads the older ones, and the next page when this one is done', async () => {
    queue([5, 4], 4);
    CrmKnowledgeSuggestionsAPI.getMore.mockResolvedValue({
      data: { payload: suggestions([3, 2]), meta: { pending: 4 } },
    });
    const wrapper = await mountQueue();
    await find(wrapper, 'suggestions-more').trigger('click');
    await flushPromises();
    expect(CrmKnowledgeSuggestionsAPI.getMore).toHaveBeenCalledWith(4);
    expect(rows(wrapper)).toHaveLength(4);
    expect(find(wrapper, 'suggestions-more').exists()).toBe(false);

    CrmKnowledgeSuggestionsAPI.bulkReview.mockResolvedValue(
      answer(reviewed([5, 4, 3, 2]), 2)
    );
    queue([1, 0], 2);
    await checkAll(wrapper);
    await confirm(wrapper, 'approve');
    expect(CrmKnowledgeSuggestionsAPI.get).toHaveBeenCalledTimes(2);
    expect(rows(wrapper)).toHaveLength(2);
  });

  it('leaves the one being edited out of "select all", with what was typed', async () => {
    CrmKnowledgeSuggestionsAPI.bulkReview.mockResolvedValue(
      answer(reviewed([3, 1]), 1)
    );
    const wrapper = await mountQueue();
    await check(wrapper, 1);
    await wrapper
      .findAll('[data-testid="suggestion-edit"]')[1]
      .trigger('click');
    const field = () => wrapper.get('[data-testid="suggestion-form"] textarea');
    await field().setValue('Texto digitado pela pessoa.');
    await checkAll(wrapper);
    expect(find(wrapper, 'suggestions-bulk-actions').text()).toContain(
      '2 selecionadas'
    );
    await confirm(wrapper, 'approve');

    expect(CrmKnowledgeSuggestionsAPI.bulkReview.mock.calls).toEqual([
      ['approve', [3, 1]],
    ]);
    expect(rows(wrapper)).toHaveLength(1);
    expect(field().element.value).toBe('Texto digitado pela pessoa.');
    // Only the edited one is left: nothing to select.
    expect(
      wrapper.get('[data-testid="suggestions-select-all"] input').element
        .disabled
    ).toBe(true);
  });

  it.each(['approve', 'reject'])(
    'shows the next page after the last one shown goes alone (%s)',
    async action => {
      queue([5], 3);
      CrmKnowledgeSuggestionsAPI[action].mockResolvedValue({
        data: { payload: reviewed([5])[0] },
      });
      const wrapper = await mountQueue();
      let finish;
      CrmKnowledgeSuggestionsAPI.get.mockReturnValue(
        new Promise(resolve => {
          finish = resolve;
        })
      );
      await find(wrapper, `suggestion-${action}`).trigger('click');
      await flushPromises();
      expect(CrmKnowledgeSuggestionsAPI.get).toHaveBeenCalledTimes(2);
      expect(find(wrapper, 'suggestions-empty').exists()).toBe(false);

      finish({
        data: {
          payload: suggestions([4, 3]),
          history: reviewed([5]),
          meta: { pending: 2 },
        },
      });
      await flushPromises();
      expect(rows(wrapper)).toHaveLength(2);
      expect(find(wrapper, 'suggestions-more').exists()).toBe(false);
    }
  );
});
