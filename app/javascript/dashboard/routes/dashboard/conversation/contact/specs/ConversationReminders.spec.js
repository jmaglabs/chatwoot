import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import ConversationRemindersAPI from 'dashboard/api/conversationReminders';
import ConversationReminders from '../ConversationReminders.vue';

vi.mock('dashboard/api/conversationReminders', () => ({
  default: {
    listForConversation: vi.fn(),
    list: vi.fn(),
  },
}));

withFullI18n('pt_BR');

function reminder(overrides = {}) {
  return {
    id: 1,
    conversation_id: 42,
    remind_at: '2026-12-16T15:00:00Z',
    note: 'Ligar para confirmar',
    status: 'scheduled',
    cancel_on_reply: false,
    cancelled_reason: null,
    user: { id: 2, name: 'Bruno' },
    created_by: { id: 2, name: 'Bruno' },
    conversation: {
      display_id: 42,
      contact_name: 'Cliente',
      inbox_id: 7,
      inbox_name: 'Vendas',
    },
    can_manage: true,
    ...overrides,
  };
}

describe('Conversation reminders panel', () => {
  beforeEach(() => {
    ConversationRemindersAPI.listForConversation.mockReset();
  });

  it('shows the empty state when the conversation has no reminders', async () => {
    ConversationRemindersAPI.listForConversation.mockResolvedValue({
      data: { payload: [] },
    });
    const wrapper = mount(ConversationReminders, {
      props: { conversationId: 42, inboxId: 7 },
      global: {
        stubs: {
          ReminderDialog: true,
          ReminderActions: true,
        },
      },
    });
    await flushPromises();

    expect(ConversationRemindersAPI.listForConversation).toHaveBeenCalledWith(
      42
    );
    expect(wrapper.text()).toContain('Nenhum lembrete nesta conversa.');
    expect(wrapper.text()).toContain('Novo lembrete');
    wrapper.unmount();
  });

  it('renders reminders with their status chips and cancellation reason', async () => {
    ConversationRemindersAPI.listForConversation.mockResolvedValue({
      data: {
        payload: [
          reminder({ id: 1, status: 'scheduled' }),
          reminder({ id: 2, status: 'notified', note: 'Atrasado nota' }),
          reminder({ id: 3, status: 'done', note: 'Feito nota' }),
          reminder({
            id: 4,
            status: 'cancelled',
            cancelled_reason: 'customer_replied',
            note: 'Cancelado nota',
          }),
        ],
      },
    });
    const wrapper = mount(ConversationReminders, {
      props: { conversationId: 42, inboxId: 7 },
      global: {
        stubs: {
          ReminderDialog: true,
          ReminderActions: true,
        },
      },
    });
    await flushPromises();

    const text = wrapper.text();
    expect(text).toContain('Agendado');
    expect(text).toContain('Atrasado');
    expect(text).toContain('Concluído');
    expect(text).toContain('Cancelado');
    expect(text).toContain('o cliente respondeu');
    expect(text).toContain('Para: Bruno');
    expect(text).toContain('Ligar para confirmar');
    expect(text).toContain('Atrasado nota');

    const chips = wrapper.findAll('span.rounded-full');
    expect(chips.find(chip => chip.text() === 'Atrasado')?.classes()).toContain(
      'text-n-amber-11'
    );
    expect(
      chips.find(chip => chip.text() === 'Concluído')?.classes()
    ).toContain('text-n-teal-11');
    expect(chips.find(chip => chip.text() === 'Agendado')?.classes()).toContain(
      'text-n-slate-11'
    );
    expect(wrapper.findAllComponents({ name: 'ReminderActions' })).toHaveLength(
      4
    );
    wrapper.unmount();
  });
});
