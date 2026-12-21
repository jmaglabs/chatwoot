import { defineComponent, h, reactive, ref } from 'vue';
import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import CrmAiAPI from 'dashboard/api/crmAi';
import CrmFollowupsAPI from 'dashboard/api/crmFollowups';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import CrmLeadSourcesAPI from 'dashboard/api/crmLeadSources';
import { useAlert } from 'dashboard/composables';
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

const STEPS = [
  { id: 'wait_1', type: 'wait', amount: 2, unit: 'days' },
  { id: 'message_1', type: 'send_message', content: 'Oi, tudo bem?' },
  {
    id: 'condition_1',
    type: 'condition',
    rule: 'replied',
    yes: [{ id: 'end_1', type: 'end' }],
    no: [],
  },
];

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

const mountPage = () =>
  mount(FollowupBuilderPage, {
    global: {
      stubs: { Dialog: DialogStub, SidePanel: SidePanelStub, FlowRuns: true },
    },
  });

const cards = wrapper => wrapper.findAll('[data-test="step-card"]');

describe('FollowupBuilderPage', () => {
  beforeEach(() => {
    route.name = ROUTES.BUILDER;
    route.params = { flowId: '7' };
    CrmFunnelsAPI.get.mockResolvedValue({ data: { payload: [] } });
    CrmLeadSourcesAPI.get.mockResolvedValue({ data: { payload: [] } });
    CrmAiAPI.getSettings.mockResolvedValue({ data: { blocked_reason: null } });
  });

  afterEach(() => vi.clearAllMocks());

  it('draws the trigger card, the steps and the branches side by side', async () => {
    CrmFollowupsAPI.show.mockResolvedValue({ data: buildFlow() });
    const wrapper = mountPage();
    await flushPromises();

    expect(CrmFollowupsAPI.show).toHaveBeenCalledWith(7);
    expect(wrapper.find('[data-test="trigger-card"]').exists()).toBe(true);
    expect(cards(wrapper)).toHaveLength(4);
    expect(wrapper.findAll('[data-test="step-branch"]')).toHaveLength(2);
    expect(wrapper.find('[data-test="flow-status"]').text()).toBe(
      'CRM_FOLLOWUPS.OFF'
    );
  });

  it('adds a step with the + menu and opens its settings', async () => {
    CrmFollowupsAPI.show.mockResolvedValue({ data: buildFlow() });
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('[data-test="step-inserter"]').trigger('click');
    const item = wrapper
      .findAll('button')
      .find(button =>
        button.text().includes('CRM_FOLLOWUPS.STEP_TYPES.send_message')
      );
    await item.trigger('click');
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

  it('offers "resolve" only on a step that already had it', async () => {
    const RESOLVE = 'CRM_FOLLOWUPS.ACTION_KINDS.resolve';
    CrmFollowupsAPI.show.mockResolvedValue({
      data: buildFlow({
        steps: [
          { id: 'old', type: 'action', kind: 'resolve' },
          { id: 'label', type: 'action', kind: 'add_label', label: 'vip' },
        ],
      }),
    });
    const wrapper = mountPage();
    await flushPromises();

    await wrapper
      .find('[data-step-id="old"] [data-test="step-card"]')
      .trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-field="kind"]').text()).toContain(RESOLVE);
    expect(wrapper.text()).toContain('CRM_FOLLOWUPS.EDITOR.RESOLVE_HINT');

    await wrapper
      .find('[data-step-id="label"] [data-test="step-card"]')
      .trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-field="kind"]').text()).not.toContain(RESOLVE);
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
      expect.objectContaining({ name: 'Boas-vindas', steps: [] })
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

  describe('reading replies with AI', () => {
    const CLASSIFY = {
      id: 'reply_1',
      type: 'classify_reply',
      mode: 'ai',
      wait_up_to: { amount: 2, unit: 'days' },
      categories: [{ key: 'yes', label: 'Quer', keywords: [] }],
      branches: { yes: [], other: [], no_reply: [] },
    };

    const openClassifyStep = async () => {
      CrmFollowupsAPI.show.mockResolvedValue({
        data: buildFlow({ steps: [CLASSIFY] }),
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
