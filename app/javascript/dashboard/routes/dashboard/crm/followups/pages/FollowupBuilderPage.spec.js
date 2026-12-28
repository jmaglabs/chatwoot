import { defineComponent, h, reactive, ref } from 'vue';
import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import CrmAiAPI from 'dashboard/api/crmAi';
import CrmFollowupsAPI from 'dashboard/api/crmFollowups';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import CrmLeadSourcesAPI from 'dashboard/api/crmLeadSources';
import { useAlert } from 'dashboard/composables';
import FlowBoard from '../../flowBoard/FlowBoard.vue';
import { ROUTES } from '../helpers/constants';
import FollowupBuilderPage from './FollowupBuilderPage.vue';

const replace = vi.fn();
const push = vi.fn();
const route = reactive({ name: 'crm_followup', params: { flowId: '7' } });

vi.mock('vue-router', () => ({ useRouter: () => ({ push, replace }) }));

vi.mock('dashboard/api/crmFollowups', () => ({
  default: { show: vi.fn(), create: vi.fn(), update: vi.fn() },
}));
vi.mock('dashboard/api/crmAi', () => ({ default: { getSettings: vi.fn() } }));
vi.mock('dashboard/api/crmFunnels', () => ({ default: { get: vi.fn() } }));
vi.mock('dashboard/api/crmLeadSources', () => ({ default: { get: vi.fn() } }));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

vi.mock('dashboard/composables/store', async () => {
  const { ref: vueRef } = await import('vue');
  return {
    useStore: () => ({ dispatch: vi.fn() }),
    useMapGetter: () => vueRef([]),
  };
});

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    route,
    accountScopedRoute: (name, params = {}) => ({
      name,
      params: { accountId: 1, ...params },
    }),
  }),
}));

enableAutoUnmount(afterEach);

// The real dialog and side panel need <dialog>.showModal and teleports.
const useOpenState = expose => {
  const isOpen = ref(false);
  expose({
    open: () => {
      isOpen.value = true;
    },
    close: () => {
      isOpen.value = false;
    },
  });
  return isOpen;
};

const DialogStub = defineComponent({
  props: {
    title: { type: String, default: '' },
    confirmButtonLabel: { type: String, default: '' },
  },
  emits: ['confirm'],
  setup(props, { emit, expose }) {
    const isOpen = useOpenState(expose);
    return () =>
      isOpen.value
        ? h('div', { 'data-test': 'dialog' }, [
            h('p', { 'data-test': 'dialog-title' }, props.title),
            h(
              'button',
              { 'data-test': 'dialog-confirm', onClick: () => emit('confirm') },
              props.confirmButtonLabel
            ),
          ])
        : null;
  },
});

const SidePanelStub = defineComponent({
  props: { title: { type: String, default: '' } },
  setup(props, { expose, slots }) {
    const isOpen = useOpenState(expose);
    return () =>
      isOpen.value
        ? h('aside', { 'data-test': 'side-panel' }, [
            h('h2', props.title),
            slots.default?.(),
            slots.footer?.(),
          ])
        : null;
  },
});

const at = (x, y) => ({ position: { x, y } });
const STEPS = {
  start: 'wait_1',
  blocks: [
    {
      id: 'wait_1',
      type: 'wait',
      amount: 2,
      unit: 'days',
      next: 'message_1',
      ...at(0, 0),
    },
    {
      id: 'message_1',
      type: 'send_message',
      content: 'Oi, tudo bem?',
      next: 'condition_1',
      ...at(340, 0),
    },
    {
      id: 'condition_1',
      type: 'condition',
      rule: 'replied',
      yes: 'end_1',
      no: null,
      ...at(680, 0),
    },
    { id: 'end_1', type: 'end', ...at(1020, 0) },
  ],
};

const buildFlow = (attributes = {}) => ({
  id: 7,
  name: 'Orçamento sem resposta',
  description: '',
  trigger_type: 'manual',
  trigger_config: {},
  stop_on_reply: true,
  active: false,
  steps: STEPS,
  ...attributes,
});

const setView = view => localStorage.setItem('crm-followup-editor-view', view);

const mountPage = () =>
  mount(FollowupBuilderPage, {
    global: {
      stubs: {
        Dialog: DialogStub,
        SidePanel: SidePanelStub,
        // Draws nothing of Vue Flow; keeps what the page gave the board.
        FlowBoard: true,
        FlowRuns: true,
      },
    },
  });

const cards = wrapper => wrapper.findAll('[data-test="step-card"]');

describe('FollowupBuilderPage', () => {
  beforeEach(() => {
    setView('list');
    route.name = ROUTES.BUILDER;
    route.params = { flowId: '7' };
    CrmFunnelsAPI.get.mockResolvedValue({ data: { payload: [] } });
    CrmLeadSourcesAPI.get.mockResolvedValue({ data: { payload: [] } });
    CrmAiAPI.getSettings.mockResolvedValue({ data: { blocked_reason: null } });
  });

  afterEach(() => vi.clearAllMocks());

  it('lists the trigger and the steps, with where each one goes', async () => {
    CrmFollowupsAPI.show.mockResolvedValue({ data: buildFlow() });
    const wrapper = mountPage();
    await flushPromises();

    expect(CrmFollowupsAPI.show).toHaveBeenCalledWith(7);
    expect(wrapper.find('[data-test="trigger-card"]').exists()).toBe(true);
    expect(cards(wrapper)).toHaveLength(4);
    const exits = wrapper
      .find('[data-step-id="condition_1"]')
      .findAll('[data-test="step-exit"]')
      .map(exit => exit.text());
    expect(exits[0]).toContain('4. CRM_FOLLOWUPS.STEP_TYPES.end');
    expect(exits[1]).toContain('CRM_FOLLOWUPS.EXITS.ENDS');
    expect(wrapper.find('[data-test="flow-status"]').text()).toBe(
      'CRM_FOLLOWUPS.OFF'
    );
  });

  it('adds a step and opens its settings', async () => {
    CrmFollowupsAPI.show.mockResolvedValue({ data: buildFlow() });
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('[data-test="add-block"]').trigger('click');
    await wrapper.find('[data-test="add-send_message"]').trigger('click');
    await flushPromises();

    expect(cards(wrapper)).toHaveLength(5);
    expect(wrapper.find('[data-test="side-panel"]').exists()).toBe(true);
    expect(wrapper.find('[data-field="content"] textarea').exists()).toBe(true);
    expect(wrapper.text()).toContain('CRM_FOLLOWUPS.BUILDER.UNSAVED');
  });

  it('saves the flow and shows the errors of each step in red', async () => {
    CrmFollowupsAPI.show.mockResolvedValue({ data: buildFlow() });
    CrmFollowupsAPI.update.mockRejectedValue({
      response: {
        status: 422,
        data: {
          message: 'Escreva a mensagem',
          field_errors: { steps: ['Escreva a mensagem'] },
          step_errors: [
            { step_id: 'message_1', message: 'Escreva a mensagem' },
          ],
        },
      },
    });
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('[data-test="save-flow"]').trigger('click');
    await flushPromises();

    expect(CrmFollowupsAPI.update).toHaveBeenCalledWith(
      7,
      expect.objectContaining({ name: 'Orçamento sem resposta', steps: STEPS })
    );
    expect(wrapper.find('[data-test="save-error"]').text()).toBe(
      'CRM_FOLLOWUPS.BUILDER.FIX_ERRORS'
    );
    const card = wrapper.find('[data-step-id="message_1"]');
    expect(card.classes()).toContain('border-n-ruby-8');
    expect(card.find('[role="alert"]').text()).toBe('Escreva a mensagem');
    // The name of the step on top goes straight to it.
    await wrapper.find('[data-test="step-problems"] button').trigger('click');
    expect(wrapper.find('[data-test="side-panel"] h2').text()).toContain(
      'CRM_FOLLOWUPS.STEP_TYPES.send_message'
    );
    // Already shown on the step, not repeated on top of the flow.
    expect(wrapper.find('[data-test="flow-problems"]').exists()).toBe(false);
  });

  it('turns the flow on only after confirming that it sends messages', async () => {
    CrmFollowupsAPI.show.mockResolvedValue({ data: buildFlow() });
    CrmFollowupsAPI.update.mockResolvedValue({
      data: buildFlow({ active: true }),
    });
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('[data-test="activate-flow"]').trigger('click');
    expect(CrmFollowupsAPI.update).not.toHaveBeenCalled();
    expect(wrapper.find('[data-test="dialog-title"]').text()).toBe(
      'CRM_FOLLOWUPS.CONFIRM.ACTIVATE.TITLE'
    );

    await wrapper.find('[data-test="dialog-confirm"]').trigger('click');
    await flushPromises();

    expect(CrmFollowupsAPI.update).toHaveBeenCalledWith(
      7,
      expect.objectContaining({ active: true })
    );
    expect(useAlert).toHaveBeenCalledWith('CRM_FOLLOWUPS.ACTIVATED');
    expect(wrapper.find('[data-test="flow-status"]').text()).toBe(
      'CRM_FOLLOWUPS.ON'
    );
    expect(wrapper.find('[data-test="deactivate-flow"]').exists()).toBe(true);
  });

  it('does not offer to resolve the conversation', async () => {
    CrmFollowupsAPI.show.mockResolvedValue({
      data: buildFlow({
        steps: {
          start: 'label',
          blocks: [
            { id: 'label', type: 'action', kind: 'add_label', label: 'vip' },
          ],
        },
      }),
    });
    const wrapper = mountPage();
    await flushPromises();
    await wrapper
      .find('[data-step-id="label"] [data-test="step-card"]')
      .trigger('click');
    await flushPromises();

    const kinds = wrapper.find('[data-field="kind"]').text();
    expect(kinds).toContain('CRM_FOLLOWUPS.ACTION_KINDS.assign');
    expect(kinds).not.toContain('resolve');
  });

  it('asks before saving changes of a flow that is on', async () => {
    CrmFollowupsAPI.show.mockResolvedValue({
      data: buildFlow({ active: true }),
    });
    CrmFollowupsAPI.update.mockResolvedValue({
      data: buildFlow({ active: true }),
    });
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('[data-test="save-flow"]').trigger('click');
    expect(CrmFollowupsAPI.update).not.toHaveBeenCalled();
    expect(wrapper.find('[data-test="dialog-title"]').text()).toBe(
      'CRM_FOLLOWUPS.CONFIRM.SAVE_ACTIVE.TITLE'
    );
    await wrapper.find('[data-test="dialog-confirm"]').trigger('click');
    await flushPromises();

    expect(CrmFollowupsAPI.update).toHaveBeenCalledTimes(1);
    expect(useAlert).toHaveBeenCalledWith('CRM_FOLLOWUPS.SAVED');
  });

  it('creates a new flow turned off and opens its own address', async () => {
    route.name = ROUTES.NEW;
    route.params = {};
    CrmFollowupsAPI.create.mockResolvedValue({ data: buildFlow({ id: 9 }) });
    const wrapper = mountPage();
    await flushPromises();

    expect(CrmFollowupsAPI.show).not.toHaveBeenCalled();
    expect(cards(wrapper)).toHaveLength(0);
    expect(wrapper.text()).toContain('CRM_FOLLOWUPS.BUILDER.EMPTY_FLOW');

    await wrapper.find('input[data-field="name"]').setValue('Boas-vindas');
    await wrapper.find('[data-test="save-flow"]').trigger('click');
    await flushPromises();

    expect(CrmFollowupsAPI.create).toHaveBeenCalledWith(
      expect.objectContaining({
        name: 'Boas-vindas',
        steps: { start: '', blocks: [] },
      })
    );
    expect(CrmFollowupsAPI.create.mock.calls[0][0]).not.toHaveProperty(
      'active'
    );
    expect(replace).toHaveBeenCalledWith({
      name: ROUTES.BUILDER,
      params: { accountId: 1, flowId: 9 },
    });
  });

  it('says when the flow does not exist', async () => {
    CrmFollowupsAPI.show.mockRejectedValue({ response: { status: 404 } });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.text()).toContain('CRM_FOLLOWUPS.BUILDER.NOT_FOUND');
    expect(wrapper.find('[data-test="save-flow"]').exists()).toBe(false);
  });

  describe('on the board', () => {
    const openBoard = async (attributes = {}) => {
      setView('canvas');
      CrmFollowupsAPI.show.mockResolvedValue({ data: buildFlow(attributes) });
      const wrapper = mountPage();
      await flushPromises();
      return { wrapper, board: wrapper.findComponent(FlowBoard) };
    };
    const targetOf = (board, source, key) =>
      board
        .props('links')
        .find(link => link.source === source && link.key === key)?.target;

    it('draws the steps and the lines, and opens the form beside it', async () => {
      const { wrapper, board } = await openBoard();

      expect(board.props('blocks').map(block => block.id)).toEqual([
        'wait_1',
        'message_1',
        'condition_1',
        'end_1',
      ]);
      expect(targetOf(board, '__start', 'start')).toBe('wait_1');
      expect(targetOf(board, 'condition_1', 'yes')).toBe('end_1');
      expect(targetOf(board, 'condition_1', 'no')).toBeUndefined();
      expect(wrapper.find('[data-test="canvas-panel"]').exists()).toBe(false);

      board.vm.$emit('edit', 'message_1');
      await flushPromises();
      expect(
        wrapper
          .find('[data-test="canvas-panel"] [data-field="content"]')
          .exists()
      ).toBe(true);
    });

    it('refuses a line that closes a loop and says why', async () => {
      const { wrapper, board } = await openBoard();

      board.vm.$emit('connect', 'condition_1', 'no', 'wait_1');
      await flushPromises();
      expect(targetOf(board, 'condition_1', 'no')).toBeUndefined();
      expect(useAlert).toHaveBeenCalledWith('CRM_FOLLOWUPS.CANVAS.LOOP');
      expect(wrapper.text()).not.toContain('CRM_FOLLOWUPS.BUILDER.UNSAVED');

      board.vm.$emit('connect', 'condition_1', 'no', 'end_1');
      await flushPromises();
      expect(targetOf(board, 'condition_1', 'no')).toBe('end_1');
    });

    it('draws the way back of "repeat" as a dashed line', async () => {
      const { board } = await openBoard();

      board.vm.$emit(
        'add',
        'repeat',
        { id: 'condition_1', key: 'no' },
        at(1, 1).position
      );
      await flushPromises();
      board.vm.$emit('connect', 'repeat_1', 'back', 'end_1');
      expect(useAlert).toHaveBeenCalledWith('CRM_FOLLOWUPS.CANVAS.REPEAT_BACK');
      board.vm.$emit('connect', 'repeat_1', 'back', 'wait_1');
      await flushPromises();

      const back = board
        .props('links')
        .find(link => link.source === 'repeat_1');
      expect(back).toMatchObject({ target: 'wait_1', dashed: true });
      expect(board.props('canAddFrom')('repeat_1', 'back')).toBe(false);
      expect(board.props('canAddFrom')('repeat_1', 'next')).toBe(true);
    });

    it('closes the form of a removed step and joins the path', async () => {
      const { wrapper, board } = await openBoard();
      board.vm.$emit('edit', 'message_1');
      await flushPromises();

      board.vm.$emit('remove', 'message_1');
      await flushPromises();
      expect(wrapper.find('[data-test="canvas-panel"]').exists()).toBe(false);
      expect(targetOf(board, 'wait_1', 'next')).toBe('condition_1');
    });

    it('opens the name and the trigger of a new follow-up', async () => {
      route.name = ROUTES.NEW;
      route.params = {};
      const { wrapper, board } = await openBoard();

      expect(board.props('openId')).toBe('__start');
      expect(
        wrapper.find('[data-test="canvas-panel"] [data-field="name"]').exists()
      ).toBe(true);
    });

    it('leads to the first box when the name or the trigger is wrong', async () => {
      const { wrapper, board } = await openBoard();
      CrmFollowupsAPI.update.mockRejectedValue({
        response: {
          status: 422,
          data: { field_errors: { trigger_config: ['Escolha as horas'] } },
        },
      });
      await wrapper.find('[data-test="save-flow"]').trigger('click');
      await flushPromises();
      await wrapper.find('[data-test="step-problems"] button').trigger('click');

      expect(board.props('openId')).toBe('__start');
      expect(wrapper.find('[data-test="canvas-panel"]').text()).toContain(
        'Escolha as horas'
      );
    });

    it('places the steps saved before the board without asking to save', async () => {
      const { wrapper, board } = await openBoard({
        steps: {
          start: 'a',
          blocks: [
            { id: 'a', type: 'wait', amount: 1, unit: 'days', next: 'b' },
            { id: 'b', type: 'end' },
          ],
        },
      });
      const [first, second] = board.props('blocks');
      expect(second.position.x).toBeGreaterThan(first.position.x);
      expect(wrapper.text()).not.toContain('CRM_FOLLOWUPS.BUILDER.UNSAVED');
    });
  });

  describe('reading replies with AI', () => {
    const CLASSIFY = {
      id: 'reply_1',
      type: 'classify_reply',
      mode: 'ai',
      wait_up_to: { amount: 2, unit: 'days' },
      categories: [{ key: 'yes', label: 'Quer', keywords: [] }],
      branches: { yes: null, other: null, no_reply: null },
    };

    const openClassifyStep = async () => {
      CrmFollowupsAPI.show.mockResolvedValue({
        data: buildFlow({
          steps: { start: 'reply_1', blocks: [CLASSIFY] },
        }),
      });
      const wrapper = mountPage();
      await flushPromises();
      await wrapper
        .find('[data-step-id="reply_1"] [data-test="step-card"]')
        .trigger('click');
      await flushPromises();
      return wrapper;
    };

    it('warns in amber that keywords decide while the account has no AI key', async () => {
      CrmAiAPI.getSettings.mockResolvedValue({
        data: { blocked_reason: 'provider_missing' },
      });
      const wrapper = await openClassifyStep();

      const warning = wrapper.find('[data-test="ai-blocked"]');
      expect(warning.text()).toBe(
        'CRM_FOLLOWUPS.EDITOR.AI_BLOCKED.PROVIDER_MISSING'
      );
      expect(warning.classes()).toContain('text-n-amber-11');
      expect(wrapper.text()).toContain('CRM_FOLLOWUPS.EDITOR.MODE_AI_HINT');
      expect(wrapper.text()).toContain('CRM_FOLLOWUPS.EDITOR.KEYWORDS_AI');
    });

    it('shows no warning when the account AI can run', async () => {
      const wrapper = await openClassifyStep();

      expect(wrapper.find('[data-test="side-panel"]').exists()).toBe(true);
      expect(wrapper.find('[data-test="ai-blocked"]').exists()).toBe(false);
    });

    it('keeps the builder working when the AI settings cannot be read', async () => {
      CrmAiAPI.getSettings.mockRejectedValue(new Error('forbidden'));
      const wrapper = await openClassifyStep();

      expect(wrapper.find('[data-test="side-panel"]').exists()).toBe(true);
      expect(wrapper.find('[data-test="ai-blocked"]').exists()).toBe(false);
    });
  });
});
