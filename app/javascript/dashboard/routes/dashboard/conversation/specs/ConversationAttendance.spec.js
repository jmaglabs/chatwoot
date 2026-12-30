import { enableAutoUnmount, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { requestedWindow } from 'dashboard/composables/useAttendanceWindows';
import ConversationAttendance from '../ConversationAttendance.vue';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, { name } = {}) => (name ? `${key} ${name}` : key),
  }),
}));
const mockCan = vi.hoisted(() => vi.fn(() => true));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: mockCan }),
}));

enableAutoUnmount(afterEach);

const ANA = { id: 3, name: 'Ana' };
const BIA = { id: 4, name: 'Bia' };
const ME = { id: 7, name: 'Me' };

const mountBlock = ({
  assignee,
  meta = {},
  status = 'open',
  role = 'agent',
}) => {
  const wrapper = mount(ConversationAttendance, {
    global: {
      plugins: [
        createStore({
          getters: {
            getSelectedChat: () => ({
              id: 42,
              status,
              meta: { assignee, assignee_type: 'User', ...meta },
            }),
            getCurrentUser: () => ME,
            getCurrentRole: () => role,
            getCurrentAccountId: () => 1,
            'accounts/getAccount': () => () => ({ settings: {} }),
          },
        }),
      ],
      mocks: { $t: key => key },
      stubs: { Avatar: true, ContactDetailsItem: true },
    },
  });
  const at = name => wrapper.find(`[data-testid="attendance-${name}"]`);
  const buttons = () =>
    ['take', 'transfer', 'invite', 'answer-invite', 'leave'].filter(name =>
      at(name).exists()
    );
  return { at, buttons };
};

describe('ConversationAttendance', () => {
  beforeEach(() => {
    requestedWindow.value = null;
    mockCan.mockReturnValue(true);
  });

  it.each([
    ['nobody has it', { assignee: null }, ['take', 'transfer']],
    ['it is mine', { assignee: ME }, ['transfer', 'invite']],
    [
      'it is mine and resolved',
      { assignee: ME, status: 'resolved' },
      ['transfer'],
    ],
    ['a colleague has it', { assignee: ANA }, []],
    [
      'I am a guest',
      { assignee: ANA, meta: { co_assignees: [ME] } },
      ['leave'],
    ],
    [
      'I was invited',
      { assignee: ANA, meta: { invited_people: [ME] } },
      ['answer-invite'],
    ],
    [
      'I am an administrator',
      { assignee: ANA, role: 'administrator' },
      ['take', 'transfer', 'invite'],
    ],
  ])('offers the right steps when %s', (_, options, expected) => {
    expect(mountBlock(options).buttons()).toEqual(expected);
  });

  it('asks in windows', async () => {
    const mine = mountBlock({
      assignee: ME,
      meta: { co_assignees: [ANA], invited_people: [BIA] },
    });
    await mine.at('transfer').trigger('click');
    expect(requestedWindow.value.kind).toBe('transfer');
    await mine.at('invite').trigger('click');
    expect(requestedWindow.value.kind).toBe('invite');
    await mine.at('guest-remove').trigger('click');
    expect(requestedWindow.value.title).toContain('REMOVE.TITLE Ana');
    await mine.at('invited-remove').trigger('click');
    expect(requestedWindow.value.title).toContain('CANCEL_INVITE.TITLE Bia');
  });

  it('shows who answers together without letting a guest take them out', async () => {
    const guest = mountBlock({
      assignee: ANA,
      meta: { co_assignees: [ME, BIA] },
    });
    expect(guest.at('guest').exists()).toBe(true);
    expect(guest.at('guest-remove').exists()).toBe(false);
    await guest.at('leave').trigger('click');
    expect(requestedWindow.value.title).toContain('LEAVE.TITLE');
  });

  it('offers nothing to pass on without the right to assign', () => {
    mockCan.mockReturnValue(false);
    expect(mountBlock({ assignee: ME }).buttons()).toEqual([]);
  });
});
