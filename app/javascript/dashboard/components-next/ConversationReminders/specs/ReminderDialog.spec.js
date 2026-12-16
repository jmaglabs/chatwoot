import { flushPromises, mount } from '@vue/test-utils';
import { nextTick, ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import ConversationRemindersAPI from 'dashboard/api/conversationReminders';
import ReminderDialog from '../ReminderDialog.vue';

const storeMocks = vi.hoisted(() => ({
  dispatch: vi.fn(() => Promise.resolve()),
  getters: {},
}));

vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch: storeMocks.dispatch }),
  useMapGetter: key => storeMocks.getters[key],
}));
vi.mock('dashboard/api/conversationReminders', () => ({
  default: { create: vi.fn(), update: vi.fn() },
}));
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    name: 'Dialog',
    props: ['title', 'confirmButtonLabel', 'cancelButtonLabel', 'isLoading'],
    emits: ['confirm', 'close'],
    template: '<div><slot /></div>',
    methods: { open: vi.fn(), close: vi.fn() },
  },
}));

withFullI18n('en');

const agents = [
  {
    id: 1,
    name: 'Ana Paula',
    available_name: 'Ana',
    assignee_type: 'User',
    confirmed: true,
  },
  {
    id: 2,
    name: 'Bruno Lima',
    available_name: 'Bruno',
    assignee_type: 'User',
    confirmed: true,
  },
  {
    id: 3,
    name: 'Robô',
    assignee_type: 'AgentBot',
    confirmed: true,
  },
];

function renderDialog() {
  return mount(ReminderDialog, {
    props: { conversationId: 42, inboxId: 7 },
  });
}

function findButton(wrapper, text) {
  return wrapper.findAll('button').find(button => button.text() === text);
}

describe('Reminder dialog', () => {
  beforeEach(() => {
    storeMocks.dispatch.mockClear();
    storeMocks.getters = {
      getCurrentUser: ref({ id: 1, name: 'Ana' }),
      'inboxAssignableAgents/getAssignableAgents': ref(() => agents),
    };
    ConversationRemindersAPI.create.mockResolvedValue({});
    ConversationRemindersAPI.update.mockResolvedValue({});
  });

  afterEach(() => {
    vi.useRealTimers();
  });

  it('opens with no target selected and saves the payload', async () => {
    const wrapper = renderDialog();
    wrapper.vm.open();
    await flushPromises();

    expect(storeMocks.dispatch).toHaveBeenCalledWith(
      'inboxAssignableAgents/fetch',
      [7]
    );
    const select = wrapper.get('select');
    expect(select.element.value).toBe('');
    expect(select.text()).toContain('Select…');
    expect(select.text()).toContain('Me (Ana)');
    expect(select.text()).toContain('Bruno');
    expect(select.text()).not.toContain('Robô');

    await wrapper
      .get('input[type="datetime-local"]')
      .setValue('2026-12-16T12:30');
    await select.setValue('2');
    await wrapper.get('textarea').setValue('Call to confirm the quote');
    await wrapper.get('input[type="checkbox"]').setValue(true);
    wrapper.findComponent({ name: 'Dialog' }).vm.$emit('confirm');
    await flushPromises();

    expect(ConversationRemindersAPI.create).toHaveBeenCalledWith(42, {
      remind_at: new Date('2026-12-16T12:30').toISOString(),
      user_id: 2,
      note: 'Call to confirm the quote',
      cancel_on_reply: true,
    });
    expect(wrapper.emitted('saved')).toHaveLength(1);
    wrapper.unmount();
  });

  it('fills the date with the quick options using local time', async () => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date('2026-12-16T10:15:00Z'));
    const wrapper = renderDialog();
    wrapper.vm.open();
    await nextTick();

    const input = wrapper.get('input[type="datetime-local"]');
    expect(input.element.value).toBe('');

    await findButton(wrapper, 'In 1 hour').trigger('click');
    expect(input.element.value).toBe('2026-12-16T11:15');

    await findButton(wrapper, 'Tomorrow at 9 AM').trigger('click');
    expect(input.element.value).toBe('2026-12-17T09:00');

    await findButton(wrapper, 'Monday at 9 AM').trigger('click');
    expect(input.element.value).toBe('2026-12-21T09:00');
    wrapper.unmount();
  });

  it('shows the current target and reminder when editing', async () => {
    const wrapper = renderDialog();
    wrapper.vm.open({
      id: 9,
      remind_at: '2026-12-17T12:00:00Z',
      user: { id: 2, name: 'Bruno' },
      note: 'Old note',
      cancel_on_reply: true,
    });
    await nextTick();

    expect(wrapper.get('select').element.value).toBe('2');
    expect(wrapper.get('input[type="datetime-local"]').element.value).toBe(
      '2026-12-17T12:00'
    );
    await wrapper.get('textarea').setValue('New note');
    wrapper.findComponent({ name: 'Dialog' }).vm.$emit('confirm');
    await flushPromises();

    expect(ConversationRemindersAPI.update).toHaveBeenCalledWith(42, 9, {
      remind_at: '2026-12-17T12:00:00.000Z',
      user_id: 2,
      note: 'New note',
      cancel_on_reply: true,
    });
    wrapper.unmount();
  });

  it('requires a date and a target and shows API validation messages', async () => {
    const wrapper = renderDialog();
    wrapper.vm.open();
    await nextTick();

    wrapper.findComponent({ name: 'Dialog' }).vm.$emit('confirm');
    await nextTick();
    expect(wrapper.get('[role="alert"]').text()).toContain(
      'Choose a date and time and who the reminder is for.'
    );
    expect(ConversationRemindersAPI.create).not.toHaveBeenCalled();

    ConversationRemindersAPI.create.mockRejectedValue({
      response: {
        data: { message: 'Choose a time at least 1 minute from now' },
      },
    });
    await wrapper
      .get('input[type="datetime-local"]')
      .setValue('2026-12-16T12:30');
    await wrapper.get('select').setValue('2');
    wrapper.findComponent({ name: 'Dialog' }).vm.$emit('confirm');
    await flushPromises();

    expect(wrapper.get('[role="alert"]').text()).toContain(
      'Choose a time at least 1 minute from now'
    );
    wrapper.unmount();
  });
});
