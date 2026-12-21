import {
  enableAutoUnmount,
  flushPromises,
  mount,
  RouterLinkStub,
} from '@vue/test-utils';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import { useAlert } from 'dashboard/composables';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { ROUTES } from '../helpers/constants';
import ConversationFunnels from './ConversationFunnels.vue';

const denied = vi.hoisted(() => new Set());

vi.mock('dashboard/api/crmFunnels', () => ({
  default: {
    getConversationTasks: vi.fn(),
    moveTask: vi.fn(),
    addConversationToFunnel: vi.fn(),
  },
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: permission => !denied.has(permission) }),
}));

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params = {}, query = {}) => ({
      name,
      params: { accountId: 1, ...params },
      query: { ...query },
    }),
  }),
}));

enableAutoUnmount(afterEach);
afterEach(() => denied.clear());

const stage = (id, name) => ({ id, name, color: '#3B82F6', kind: 'open' });

const buildFunnels = () => [
  {
    id: 3,
    name: 'Vendas',
    stages: [stage(31, 'Novo lead'), stage(32, 'Proposta enviada')],
  },
  {
    id: 4,
    name: 'Suporte',
    stages: [stage(41, 'Aberto'), stage(42, 'Resolvido')],
  },
  { id: 5, name: 'Recrutamento', stages: [stage(51, 'Triagem')] },
];

const buildTask = (attributes = {}) => ({
  id: 70,
  funnel_id: 3,
  stage_id: 31,
  title: 'Proposta para a Acme',
  conversation: { id: 400, display_id: 12, inbox_id: 2 },
  funnel: { id: 3, name: 'Vendas' },
  ...attributes,
});

const respondWith = (tasks, funnels = buildFunnels()) => ({
  data: { payload: tasks, funnels },
});

const mountSection = () =>
  mount(ConversationFunnels, {
    props: { conversationId: 12 },
    global: { stubs: { RouterLink: RouterLinkStub } },
  });

const buttonWith = (wrapper, label) =>
  wrapper.findAll('button').find(button => button.text() === label);

const optionLabels = select =>
  select.findAll('option:not([disabled])').map(option => option.text());

describe('ConversationFunnels', () => {
  afterEach(() => {
    vi.useRealTimers();
    vi.clearAllMocks();
  });

  it('lists the funnels of the conversation with their stage', async () => {
    CrmFunnelsAPI.getConversationTasks.mockResolvedValue(
      respondWith([buildTask()])
    );
    const wrapper = mountSection();
    await flushPromises();

    expect(CrmFunnelsAPI.getConversationTasks).toHaveBeenCalledWith(12);
    expect(wrapper.find('[data-test="funnels-count"]').text()).toBe('1');
    const row = wrapper.find('[data-task-id="70"]');
    expect(row.text()).toContain('Vendas');
    expect(row.find('select').element.value).toBe('31');
    expect(optionLabels(row.find('select'))).toEqual([
      'Novo lead',
      'Proposta enviada',
    ]);
    expect(wrapper.findComponent(RouterLinkStub).props('to')).toEqual({
      name: ROUTES.TASK,
      params: { accountId: 1, funnelId: 3, taskId: 70 },
      query: {},
    });
  });

  it('moves the task to the chosen stage', async () => {
    CrmFunnelsAPI.getConversationTasks.mockResolvedValue(
      respondWith([buildTask()])
    );
    CrmFunnelsAPI.moveTask.mockResolvedValue({
      data: buildTask({ stage_id: 32 }),
    });
    const wrapper = mountSection();
    await flushPromises();

    await wrapper.find('[data-task-id="70"] select').setValue(32);
    await flushPromises();

    expect(CrmFunnelsAPI.moveTask).toHaveBeenCalledWith(3, 70, {
      stageId: 32,
      position: 0,
    });
    expect(useAlert).toHaveBeenCalledWith(
      'CRM_FUNNELS.CONVERSATION.STAGE_CHANGED'
    );
    expect(wrapper.find('[data-task-id="70"] select').element.value).toBe('32');
  });

  it('puts the task back in its stage when the move fails', async () => {
    CrmFunnelsAPI.getConversationTasks.mockResolvedValue(
      respondWith([buildTask()])
    );
    CrmFunnelsAPI.moveTask.mockRejectedValue({
      response: { data: { message: 'Esta etapa não existe mais.' } },
    });
    const wrapper = mountSection();
    await flushPromises();

    await wrapper.find('[data-task-id="70"] select').setValue(32);
    await flushPromises();

    expect(wrapper.find('[data-task-id="70"] select').element.value).toBe('31');
    expect(useAlert).toHaveBeenCalledWith('Esta etapa não existe mais.');
  });

  it('adds the conversation to another funnel chosen by the user', async () => {
    const added = buildTask({
      id: 71,
      funnel_id: 4,
      stage_id: 42,
      funnel: { id: 4, name: 'Suporte' },
    });
    CrmFunnelsAPI.getConversationTasks
      .mockResolvedValueOnce(respondWith([buildTask()]))
      .mockResolvedValueOnce(respondWith([buildTask(), added]));
    CrmFunnelsAPI.addConversationToFunnel.mockResolvedValue({ data: added });
    const wrapper = mountSection();
    await flushPromises();

    expect(wrapper.find('form').exists()).toBe(false);
    await buttonWith(wrapper, 'CRM_FUNNELS.CONVERSATION.ADD').trigger('click');

    const [funnelSelect, stageSelect] = wrapper.findAll('form select');
    expect(funnelSelect.element.value).toBe('');
    expect(stageSelect.element.value).toBe('');
    expect(stageSelect.attributes('disabled')).toBeDefined();
    // A conversation has at most one task in each funnel.
    expect(optionLabels(funnelSelect)).toEqual(['Suporte', 'Recrutamento']);

    await funnelSelect.setValue(4);
    expect(stageSelect.attributes('disabled')).toBeUndefined();
    expect(stageSelect.element.value).toBe('');
    expect(optionLabels(stageSelect)).toEqual(['Aberto', 'Resolvido']);

    await stageSelect.setValue(42);
    await wrapper.find('form').trigger('submit');
    await flushPromises();

    expect(CrmFunnelsAPI.addConversationToFunnel).toHaveBeenCalledWith(12, {
      funnelId: 4,
      stageId: 42,
    });
    expect(useAlert).toHaveBeenCalledWith('CRM_FUNNELS.CONVERSATION.ADDED');
    expect(CrmFunnelsAPI.getConversationTasks).toHaveBeenCalledTimes(2);
    expect(wrapper.find('[data-task-id="71"]').exists()).toBe(true);
    expect(wrapper.find('form').exists()).toBe(false);
  });

  it('does not add before both funnel and stage are chosen', async () => {
    CrmFunnelsAPI.getConversationTasks.mockResolvedValue(respondWith([]));
    const wrapper = mountSection();
    await flushPromises();

    expect(wrapper.text()).toContain('CRM_FUNNELS.CONVERSATION.EMPTY');
    await buttonWith(wrapper, 'CRM_FUNNELS.CONVERSATION.ADD').trigger('click');
    await wrapper.findAll('form select')[0].setValue(5);
    await wrapper.find('form').trigger('submit');
    await flushPromises();

    expect(CrmFunnelsAPI.addConversationToFunnel).not.toHaveBeenCalled();
    expect(
      buttonWith(wrapper, 'CRM_FUNNELS.CONVERSATION.SUBMIT').attributes(
        'disabled'
      )
    ).toBeDefined();
  });

  it('reloads when a task of this conversation changes elsewhere', async () => {
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });
    CrmFunnelsAPI.getConversationTasks.mockResolvedValue(
      respondWith([buildTask()])
    );
    mountSection();
    await flushPromises();

    emitter.emit(BUS_EVENTS.CRM_TASK_UPDATED, {
      funnel_id: 3,
      task: { id: 90, conversation: { display_id: 55 } },
    });
    await vi.advanceTimersByTimeAsync(600);
    expect(CrmFunnelsAPI.getConversationTasks).toHaveBeenCalledTimes(1);

    emitter.emit(BUS_EVENTS.CRM_TASK_CREATED, {
      funnel_id: 4,
      task: { id: 72, conversation: { display_id: 12 } },
    });
    await vi.advanceTimersByTimeAsync(600);
    await flushPromises();
    expect(CrmFunnelsAPI.getConversationTasks).toHaveBeenCalledTimes(2);
  });

  it('offers to try again when the list cannot be loaded', async () => {
    CrmFunnelsAPI.getConversationTasks
      .mockRejectedValueOnce(new Error('offline'))
      .mockResolvedValueOnce(respondWith([], []));
    const wrapper = mountSection();
    await flushPromises();

    expect(wrapper.find('[role="alert"]').text()).toBe(
      'CRM_FUNNELS.CONVERSATION.LOAD_ERROR'
    );
    await buttonWith(wrapper, 'CRM_FUNNELS.RETRY').trigger('click');
    await flushPromises();

    expect(wrapper.find('[role="alert"]').exists()).toBe(false);
    expect(wrapper.text()).toContain('CRM_FUNNELS.CONVERSATION.NO_FUNNELS');
  });

  it('only shows the cards to who cannot change them', async () => {
    denied.add('crm_edit');
    CrmFunnelsAPI.getConversationTasks.mockResolvedValue(
      respondWith([buildTask()])
    );
    const wrapper = mountSection();
    await flushPromises();

    expect(wrapper.text()).toContain('Vendas');
    expect(wrapper.find('select').element.disabled).toBe(true);
    expect(buttonWith(wrapper, 'CRM_FUNNELS.CONVERSATION.ADD')).toBeUndefined();
    expect(wrapper.text()).not.toContain(
      'CRM_FUNNELS.CONVERSATION.ALL_FUNNELS_USED'
    );
  });
});
