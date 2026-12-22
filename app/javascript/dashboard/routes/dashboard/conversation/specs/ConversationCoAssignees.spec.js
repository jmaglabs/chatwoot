import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { computed } from 'vue';
import ConversationCoAssignees from '../ConversationCoAssignees.vue';
import MultiselectDropdownItems from 'shared/components/ui/MultiselectDropdownItems.vue';
import { useAlert } from 'dashboard/composables';

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key }),
}));

let canAssign = true;
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: () => canAssign }),
}));

const AGENTS = [
  { id: 0, name: 'None' },
  { id: 3, name: 'Ana', assignee_type: 'User' },
  { id: 7, name: 'Eu', assignee_type: 'User' },
  { id: 9, name: 'Bia', assignee_type: 'User' },
  { id: 50, name: 'Robô', assignee_type: 'AgentBot' },
];
vi.mock('dashboard/composables/useAgentsList', () => ({
  useAgentsList: () => ({ agentsList: computed(() => AGENTS) }),
}));

const chatOf = (assignee, coAssignees = [], assigneeType = 'User') => ({
  id: 11,
  meta: {
    assignee,
    assignee_type: assignee ? assigneeType : null,
    co_assignees: coAssignees,
  },
});

const mountBox = ({ chat, settings = {}, role = 'agent', update }) => {
  const updateCoAssignees = update || vi.fn().mockResolvedValue([]);
  const store = createStore({
    state: { chat },
    getters: {
      getSelectedChat: s => s.chat,
      getCurrentUser: () => ({ id: 7, name: 'Eu', role }),
      getCurrentRole: () => role,
      getCurrentAccountId: () => 1,
      'accounts/getAccount': () => () => ({ id: 1, settings }),
    },
    actions: { updateCoAssignees },
  });
  const wrapper = mount(ConversationCoAssignees, {
    global: {
      plugins: [store],
      stubs: {
        ContactDetailsItem: { template: '<div><slot name="button" /></div>' },
      },
      mocks: { $t: key => key },
    },
  });
  return { wrapper, updateCoAssignees };
};

const editButton = wrapper => wrapper.find('[data-testid="co-assignees-edit"]');

describe('ConversationCoAssignees', () => {
  beforeEach(() => {
    canAssign = true;
    useAlert.mockReset();
  });

  it('stays hidden while no person is assigned', () => {
    expect(mountBox({ chat: chatOf(null) }).wrapper.html()).not.toContain(
      'co-assignees'
    );
    expect(
      mountBox({
        chat: chatOf({ id: 50, name: 'Robô' }, [], 'AgentBot'),
      }).wrapper.html()
    ).not.toContain('co-assignees');
  });

  it('shows the full names of the people who also answer', () => {
    const { wrapper } = mountBox({
      chat: chatOf({ id: 3, name: 'Ana' }, [{ id: 9, name: 'Bia Souza Lima' }]),
    });
    const people = wrapper.findAll('[data-testid="co-assignees-person"]');
    expect(people).toHaveLength(1);
    expect(people[0].text()).toContain('Bia Souza Lima');
  });

  it('lets only the people answering or an administrator change the list', () => {
    const colleague = chatOf({ id: 3, name: 'Ana' });
    expect(editButton(mountBox({ chat: colleague }).wrapper).exists()).toBe(
      false
    );
    expect(
      editButton(
        mountBox({ chat: colleague, role: 'administrator' }).wrapper
      ).exists()
    ).toBe(true);
    expect(
      editButton(
        mountBox({
          chat: chatOf({ id: 3, name: 'Ana' }, [{ id: 7, name: 'Eu' }]),
        }).wrapper
      ).exists()
    ).toBe(true);
    expect(
      editButton(
        mountBox({
          chat: colleague,
          settings: { reply_only_assignee: false },
        }).wrapper
      ).exists()
    ).toBe(true);
    canAssign = false;
    expect(
      editButton(
        mountBox({ chat: chatOf({ id: 7, name: 'Eu' }) }).wrapper
      ).exists()
    ).toBe(false);
  });

  it('adds and removes a person, offering only people other than the assignee', async () => {
    const { wrapper, updateCoAssignees } = mountBox({
      chat: chatOf({ id: 7, name: 'Eu' }, [{ id: 3, name: 'Ana' }]),
    });
    await editButton(wrapper).trigger('click');
    const items = wrapper.findComponent(MultiselectDropdownItems);
    expect(items.props('options').map(option => option.id)).toEqual([3, 9]);

    items.vm.$emit('select', { id: 9, name: 'Bia' });
    await flushPromises();
    expect(updateCoAssignees.mock.calls[0][1]).toEqual({
      conversationId: 11,
      userIds: [3, 9],
    });

    items.vm.$emit('select', { id: 3, name: 'Ana' });
    await flushPromises();
    expect(updateCoAssignees.mock.calls[1][1]).toEqual({
      conversationId: 11,
      userIds: [],
    });
    expect(useAlert).toHaveBeenCalledWith(
      'CONVERSATION_SIDEBAR.CO_ASSIGNEES.SAVED'
    );
  });

  it("shows the server's reason when the change is refused", async () => {
    const update = vi.fn().mockRejectedValue({
      response: { data: { error: 'Só Ana pode mudar.' } },
    });
    const { wrapper } = mountBox({
      chat: chatOf({ id: 7, name: 'Eu' }),
      update,
    });
    await editButton(wrapper).trigger('click');
    wrapper
      .findComponent(MultiselectDropdownItems)
      .vm.$emit('select', { id: 9, name: 'Bia' });
    await flushPromises();
    expect(useAlert).toHaveBeenCalledWith('Só Ana pode mudar.');
  });
});
