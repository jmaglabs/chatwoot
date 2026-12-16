import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import ConversationRemindersAPI from 'dashboard/api/conversationReminders';
import CrmReminders from './CrmReminders.vue';

vi.mock('dashboard/api/conversationReminders', () => ({
  default: { list: vi.fn() },
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params = {}) => ({
      name,
      params: { accountId: 1, ...params },
    }),
  }),
}));

vi.mock('../settings/components/BaseSettingsHeader.vue', () => ({
  default: {
    props: ['title', 'description'],
    template:
      '<header><h1>{{ title }}</h1><p>{{ description }}</p><slot name="meta" /><slot name="tabs" /><slot name="actions" /></header>',
  },
}));

withFullI18n('pt_BR');

function reminder(id, overrides = {}) {
  return {
    id,
    conversation_id: 40 + id,
    remind_at: '2026-12-16T18:00:00Z',
    note: `Nota ${id}`,
    status: 'scheduled',
    cancel_on_reply: false,
    cancelled_reason: null,
    user: { id: 2, name: 'Bruno' },
    created_by: { id: 1, name: 'Ana' },
    conversation: {
      display_id: 40 + id,
      contact_name: `Cliente ${id}`,
      inbox_id: 7,
      inbox_name: 'Vendas',
    },
    can_manage: true,
    ...overrides,
  };
}

function renderPage() {
  return mount(CrmReminders, {
    global: {
      stubs: {
        RouterLink: RouterLinkStub,
        ReminderActions: true,
        ReminderDialog: true,
      },
    },
  });
}

describe('Reminders page', () => {
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ['Date'] });
    vi.setSystemTime(new Date('2026-12-16T10:00:00Z'));
    ConversationRemindersAPI.list.mockReset();
  });

  afterEach(() => {
    vi.useRealTimers();
  });

  it('groups pending reminders into overdue, today and upcoming', async () => {
    ConversationRemindersAPI.list.mockResolvedValue({
      data: {
        payload: [
          reminder(1, {
            status: 'notified',
            remind_at: '2026-12-16T09:00:00Z',
          }),
          reminder(2, { remind_at: '2026-12-16T18:00:00Z' }),
          reminder(3, { remind_at: '2026-12-17T12:00:00Z' }),
        ],
        next_page: null,
      },
    });
    const wrapper = renderPage();
    await flushPromises();

    expect(ConversationRemindersAPI.list).toHaveBeenCalledWith(
      { scope: 'mine', status: 'pending', page: 1 },
      expect.any(AbortSignal)
    );
    const headings = wrapper.findAll('h2').map(heading => heading.text());
    expect(headings).toEqual(['Atrasados', 'Hoje', 'Próximos']);
    expect(wrapper.findAll('h2')[0].classes()).toContain('text-n-amber-11');
    expect(wrapper.text()).toContain('Cliente 1');
    expect(wrapper.text()).toContain('Cliente 2');
    expect(wrapper.text()).toContain('Cliente 3');
    expect(wrapper.findAllComponents(RouterLinkStub)[0].props('to')).toEqual({
      name: 'inbox_conversation',
      params: { accountId: 1, conversation_id: 41 },
    });
    wrapper.unmount();
  });

  it('switches between scope and status tabs and shows the empty state', async () => {
    ConversationRemindersAPI.list
      .mockResolvedValueOnce({
        data: { payload: [reminder(1)], next_page: null },
      })
      .mockResolvedValueOnce({
        data: {
          payload: [
            reminder(2, {
              status: 'done',
              note: 'Feito',
              completed_at: '2026-12-16T09:30:00Z',
            }),
          ],
          next_page: null,
        },
      })
      .mockResolvedValueOnce({
        data: { payload: [], next_page: null },
      });
    const wrapper = renderPage();
    await flushPromises();

    const button = label =>
      wrapper.findAll('button').find(item => item.text() === label);

    await button('Concluídos').trigger('click');
    await flushPromises();
    expect(ConversationRemindersAPI.list).toHaveBeenLastCalledWith(
      { scope: 'mine', status: 'done', page: 1 },
      expect.any(AbortSignal)
    );
    expect(wrapper.text()).toContain('Feito');
    expect(wrapper.findAll('h2')).toHaveLength(0);

    await button('Criados por mim').trigger('click');
    await flushPromises();
    expect(ConversationRemindersAPI.list).toHaveBeenLastCalledWith(
      { scope: 'created', status: 'done', page: 1 },
      expect.any(AbortSignal)
    );
    expect(wrapper.text()).toContain('Nenhum lembrete concluído.');
    wrapper.unmount();
  });

  it('shows the pending empty state and loads the next page', async () => {
    ConversationRemindersAPI.list
      .mockResolvedValueOnce({
        data: { payload: [reminder(1)], next_page: 2 },
      })
      .mockResolvedValueOnce({
        data: { payload: [reminder(2)], next_page: null },
      })
      .mockResolvedValueOnce({
        data: { payload: [], next_page: null },
      });
    const wrapper = renderPage();
    await flushPromises();

    await wrapper
      .findAll('button')
      .find(button => button.text() === 'Carregar mais')
      .trigger('click');
    await flushPromises();
    expect(ConversationRemindersAPI.list).toHaveBeenLastCalledWith(
      { scope: 'mine', status: 'pending', page: 2 },
      expect.any(AbortSignal)
    );
    expect(wrapper.text()).toContain('Cliente 2');

    wrapper.unmount();

    ConversationRemindersAPI.list.mockResolvedValue({
      data: { payload: [], next_page: null },
    });
    const emptyWrapper = renderPage();
    await flushPromises();
    expect(emptyWrapper.text()).toContain(
      'Nenhum lembrete pendente. Crie um pelo painel lateral da conversa.'
    );
    emptyWrapper.unmount();
  });
});
