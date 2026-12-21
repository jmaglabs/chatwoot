import { shallowMount } from '@vue/test-utils';
import { createStore } from 'vuex';
import ResolveAction from 'dashboard/components/buttons/ResolveAction.vue';
import LabelBox from 'dashboard/routes/dashboard/conversation/labels/LabelBox.vue';
import MacroItem from 'dashboard/routes/dashboard/conversation/Macros/MacroItem.vue';
import AddLabel from 'shared/components/ui/dropdown/AddLabel.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import ContextMenu from '../contextMenu/Index.vue';
import MacroList from '../MacroList.vue';

const denied = vi.hoisted(() => new Set());
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({
    can: permission => !denied.has(permission),
    isFeatureFlagEnabled: () => true,
    checkPermissions: () => true,
  }),
}));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin: { value: false } }),
}));
vi.mock('vue-i18n', async original => ({
  ...(await original()),
  useI18n: () => ({ t: key => key }),
}));

const macros = [
  { id: 7, name: 'Responder', actions: [{ action_name: 'send_message' }] },
  { id: 8, name: 'Marcar', actions: [{ action_name: 'add_label' }] },
];
vi.mock('dashboard/composables/useOrderedMacros', () => ({
  useOrderedMacros: () => ({ orderedMacros: { value: macros } }),
}));

const chat = {
  id: 1,
  inbox_id: 1,
  status: 'open',
  labels: ['vip'],
  meta: {},
  custom_attributes: {},
};
const buildStore = () =>
  createStore({
    getters: {
      getSelectedChat: () => chat,
      getCurrentUser: () => ({ id: 7, accounts: [{ id: 1 }] }),
      getCurrentUserID: () => 7,
      getCurrentAccountId: () => 1,
      getUISettings: () => ({}),
      'agents/getAgents': () => [],
      'attributes/getConversationAttributes': () => [],
      'accounts/isFeatureEnabledonAccount': () => () => false,
      'macros/getUIFlags': () => ({}),
      'labels/getConversationLabels': () => [{ id: 1, title: 'vip' }],
      'labels/getLabels': () => [{ id: 1, title: 'vip' }],
      'teams/getTeams': () => [{ id: 1, name: 'Vendas' }],
      'inboxAssignableAgents/getAssignableAgents': () => () => [{ id: 7 }],
      'inboxAssignableAgents/getUIFlags': () => ({}),
      'conversationLabels/getUIFlags': () => ({}),
      'conversationLabels/getConversationLabels': () => () => ['vip'],
    },
    actions: { 'inboxAssignableAgents/fetch': () => {} },
  });

const render = (component, props = {}) =>
  shallowMount(component, {
    props,
    global: {
      plugins: [buildStore()],
      mocks: { $t: key => key },
      directives: { tooltip: {}, onClickaway: {} },
      stubs: { WootLabel: true, WootButton: true, transition: false },
    },
  });

describe('what a limited role sees in the conversation', () => {
  afterEach(() => denied.clear());

  it('shows the resolve button only to who can change the conversation', () => {
    expect(render(ResolveAction).find('.resolve-actions').exists()).toBe(true);

    denied.add('conversation_update');
    expect(render(ResolveAction).find('.resolve-actions').exists()).toBe(false);
  });

  it('shows the labels without the ways to change them', () => {
    expect(render(LabelBox).findComponent(AddLabel).exists()).toBe(true);

    denied.add('conversation_update');
    expect(render(LabelBox).findComponent(AddLabel).exists()).toBe(false);
  });

  it('disables a macro with an action the role cannot do', () => {
    const runButton = macro =>
      render(MacroItem, { macro })
        .findAllComponents(NextButton)[1]
        .attributes('disabled');
    denied.add('conversation_reply');

    expect(runButton(macros[0])).toBeDefined();
    expect(runButton(macros[1])).toBeUndefined();
  });

  it('leaves that macro out of the picker of the reply box', () => {
    const names = () =>
      render(MacroList)
        .findComponent({ name: 'CaretAnchoredPicker' })
        .props('items')
        .map(item => item.label);
    expect(names()).toEqual(['Responder', 'Marcar']);

    denied.add('conversation_reply');
    expect(names()).toEqual(['Marcar']);
  });

  it('keeps only what the role can do in the right-click menu', () => {
    const shown = () => {
      const menu = render(ContextMenu, {
        chatId: 1,
        inboxId: 1,
        status: 'open',
      });
      return ['status', 'snooze', 'priority', 'label', 'agent', 'team'].filter(
        key => menu.vm.isAllowed([key])
      );
    };
    expect(shown()).toHaveLength(6);

    denied.add('conversation_update');
    expect(shown()).toEqual(['agent', 'team']);

    denied.add('conversation_assign');
    expect(shown()).toEqual([]);
  });
});
