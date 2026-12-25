import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import BulkActions from '../Index.vue';

const { onUpdateConversations, getters, dialogOpen, analysisOpen } = vi.hoisted(
  () => ({
    onUpdateConversations: vi.fn(),
    getters: {},
    dialogOpen: vi.fn(),
    analysisOpen: vi.fn(),
  })
);

vi.mock('dashboard/composables/chatlist/useBulkActions.js', () => ({
  useBulkActions: () => ({
    onAssignAgent: vi.fn(),
    onAssignLabels: vi.fn(),
    onRemoveLabels: vi.fn(),
    onAssignTeamsForBulk: vi.fn(),
    onUpdateConversations,
    onExecuteMacro: vi.fn(),
  }),
}));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: () => true, isFeatureFlagEnabled: () => false }),
}));
vi.mock('dashboard/composables/store.js', async () => {
  const { computed } = await import('vue');
  return { useMapGetter: name => computed(() => getters[name]) };
});

withFullI18n('pt_BR');

const DialogStub = {
  name: 'Dialog',
  props: ['title', 'description', 'confirmButtonLabel'],
  emits: ['confirm', 'close'],
  methods: { open: dialogOpen, close: vi.fn() },
  template:
    '<div data-testid="confirm-dialog">{{ title }} {{ description }}<button data-testid="confirm" @click="$emit(\'confirm\')" /></div>',
};
const UpdateStub = {
  name: 'BulkUpdateActions',
  emits: ['update'],
  template:
    '<button data-testid="resolve" @click="$emit(\'update\', \'resolved\', null)" />',
};

const conversationsWith = count =>
  Array.from({ length: count }, (_, index) => ({ id: index + 1 }));

const mountBar = (props = {}) =>
  mount(BulkActions, {
    props,
    global: {
      directives: { tooltip: {} },
      stubs: {
        Dialog: DialogStub,
        BulkUpdateActions: UpdateStub,
        BulkLabelActions: true,
        BulkAgentActions: true,
        BulkTeamActions: true,
        BulkMacroActions: true,
        PendingAnalysisDialog: {
          name: 'PendingAnalysisDialog',
          methods: { open: analysisOpen },
          template: '<div data-testid="analysis-dialog" />',
        },
        CustomSnoozeModal: true,
        'woot-modal': true,
      },
    },
  });

const byTestId = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);

describe('conversation bulk action bar', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    Object.assign(getters, {
      getAllConversations: [],
      'bulkActions/getSelectedConversationIdSet': new Set(),
      'bulkActions/getWholeList': null,
      'bulkActions/getProgress': null,
      getCurrentRole: 'agent',
    });
  });

  it('uses the singular for one conversation and the plural for more', () => {
    expect(
      byTestId(
        mountBar({ conversations: conversationsWith(1) }),
        'bulk-selected-label'
      ).text()
    ).toBe('1 conversa selecionada');
    expect(
      byTestId(
        mountBar({ conversations: conversationsWith(3) }),
        'bulk-selected-label'
      ).text()
    ).toBe('3 conversas selecionadas');
  });

  it('offers the whole list once every loaded conversation is selected', async () => {
    const wrapper = mountBar({
      conversations: conversationsWith(25),
      allConversationsSelected: true,
      canSelectWholeList: true,
      visibleCount: 25,
      listTotal: 272,
      listName: 'Não atribuídas',
    });

    const link = byTestId(wrapper, 'bulk-select-whole-list');
    expect(link.text()).toContain('272');
    expect(link.text()).toContain('Não atribuídas');
    await link.trigger('click');
    expect(wrapper.emitted('selectWholeList')).toHaveLength(1);
  });

  it('offers "Selecionar todas" inside the bar while only some are selected', async () => {
    const wrapper = mountBar({ conversations: conversationsWith(1) });

    const selectVisible = byTestId(wrapper, 'bulk-select-visible');
    expect(selectVisible.text()).toBe('Selecionar todas');
    await selectVisible.trigger('click');
    expect(wrapper.emitted('selectAllConversations')).toEqual([[true]]);
  });

  it('shows no selection notice when every conversation of the list is selected', () => {
    const wrapper = mountBar({
      conversations: conversationsWith(3),
      allConversationsSelected: true,
      visibleCount: 3,
      listTotal: 3,
      listName: 'Não atribuídas',
    });

    expect(byTestId(wrapper, 'bulk-selection-notice').exists()).toBe(false);
  });

  it('names a filter as "deste filtro" instead of a generic title', () => {
    const wrapper = mountBar({
      conversations: conversationsWith(25),
      allConversationsSelected: true,
      canSelectWholeList: true,
      visibleCount: 25,
      listTotal: 40,
      listName: '',
    });

    expect(byTestId(wrapper, 'bulk-select-whole-list').text()).toBe(
      'Selecionar todas as 40 deste filtro'
    );
  });

  it('only mentions conversations off the screen when there are some', async () => {
    const onScreen = mountBar({ conversations: conversationsWith(26) });
    await byTestId(onScreen, 'resolve').trigger('click');
    expect(byTestId(onScreen, 'confirm-dialog').text()).not.toContain(
      'não aparecem na tela'
    );

    const offScreen = mountBar({
      conversations: conversationsWith(272),
      offScreenCount: 247,
    });
    await byTestId(offScreen, 'resolve').trigger('click');
    expect(byTestId(offScreen, 'confirm-dialog').text()).toContain(
      'inclusive as que não aparecem na tela'
    );
  });

  it('applies a small change at once', async () => {
    const wrapper = mountBar({ conversations: conversationsWith(3) });

    await byTestId(wrapper, 'resolve').trigger('click');

    expect(dialogOpen).not.toHaveBeenCalled();
    expect(onUpdateConversations).toHaveBeenCalledWith('resolved', null);
  });

  it('asks before a change on the whole list and applies it after yes', async () => {
    getters['bulkActions/getWholeList'] = {
      count: 272,
      truncated: false,
      limit: 10000,
    };
    const wrapper = mountBar({ conversations: conversationsWith(272) });

    await byTestId(wrapper, 'resolve').trigger('click');
    expect(dialogOpen).toHaveBeenCalled();
    expect(onUpdateConversations).not.toHaveBeenCalled();
    expect(byTestId(wrapper, 'confirm-dialog').text()).toContain('272');

    await byTestId(wrapper, 'confirm').trigger('click');
    await flushPromises();
    expect(onUpdateConversations).toHaveBeenCalledWith('resolved', null);
  });

  it('lets only administrators send the selected ones to the AI analysis', async () => {
    const agent = mountBar({ conversations: [4, 5] });
    expect(byTestId(agent, 'bulk-ai-analysis').exists()).toBe(false);

    getters.getCurrentRole = 'administrator';
    const wrapper = mountBar({ conversations: [4, 5] });
    await byTestId(wrapper, 'bulk-ai-analysis').trigger('click');

    expect(analysisOpen).toHaveBeenCalledWith({ ids: [4, 5] });
  });
});
