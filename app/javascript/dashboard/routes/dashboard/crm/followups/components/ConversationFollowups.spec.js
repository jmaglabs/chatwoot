import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import CrmFollowupsAPI from 'dashboard/api/crmFollowups';
import { useAlert } from 'dashboard/composables';
import ConversationFollowups from './ConversationFollowups.vue';

const denied = vi.hoisted(() => new Set());
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: permission => !denied.has(permission) }),
}));
afterEach(() => denied.clear());

vi.mock('dashboard/api/crmFollowups', () => ({
  default: {
    getConversationRuns: vi.fn(),
    startConversationRun: vi.fn(),
    changeConversationRun: vi.fn(),
  },
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

enableAutoUnmount(afterEach);

const FLOWS = [
  { id: 7, name: 'Orçamento sem resposta', trigger_type: 'manual' },
  { id: 8, name: 'Boas-vindas', trigger_type: 'lead_received' },
];

const buildRun = (attributes = {}) => ({
  id: 90,
  flow_id: 7,
  flow_name: 'Orçamento sem resposta',
  status: 'waiting',
  current_step_id: 'wait_1',
  current_step_type: 'wait',
  wake_at: '2026-12-17T12:00:00Z',
  start_reason: 'manual',
  end_reason: null,
  paused_at: null,
  next_step: {
    type: 'send_message',
    at: '2026-12-17T12:00:00Z',
    awaiting_reply: false,
    preview: 'Oi Ana, tudo bem?',
    window_closed: false,
  },
  ...attributes,
});

const respondWith = (runs, flows = FLOWS) => ({
  data: { payload: runs, flows },
});

const mountSection = (conversationId = 12) =>
  mount(ConversationFollowups, { props: { conversationId } });

const flowOptions = wrapper =>
  wrapper
    .find('[data-test="flow-select"] select')
    .findAll('option:not([disabled])')
    .map(option => option.text());

describe('ConversationFollowups', () => {
  afterEach(() => vi.clearAllMocks());

  it('does not offer to start one to a role that only reads', async () => {
    denied.add('conversation_reply');
    CrmFollowupsAPI.getConversationRuns.mockResolvedValue(
      respondWith([buildRun()])
    );
    const wrapper = mountSection();
    await flushPromises();

    expect(wrapper.findAll('[data-test="active-run"]')).toHaveLength(1);
    expect(wrapper.find('[data-test="start-run"]').exists()).toBe(false);
  });

  it('lists only the runs in progress with their step and what comes next', async () => {
    CrmFollowupsAPI.getConversationRuns.mockResolvedValue(
      respondWith([
        buildRun(),
        buildRun({
          id: 91,
          flow_id: 8,
          status: 'completed',
          end_reason: 'flow_finished',
        }),
      ])
    );
    const wrapper = mountSection();
    await flushPromises();

    expect(CrmFollowupsAPI.getConversationRuns).toHaveBeenCalledWith(12);
    const runs = wrapper.findAll('[data-test="active-run"]');
    expect(runs).toHaveLength(1);
    expect(runs[0].text()).toContain('Orçamento sem resposta');
    expect(runs[0].text()).toContain('CRM_FOLLOWUPS.PANEL.CURRENT_STEP');
    expect(runs[0].find('[data-test="next-step"]').text()).toContain(
      'CRM_FOLLOWUPS.NEXT_STEP.'
    );
    expect(runs[0].find('[data-test="next-step-preview"]').text()).toBe(
      'Oi Ana, tudo bem?'
    );
    expect(runs[0].find('[data-test="next-step-window"]').exists()).toBe(false);
  });

  it('offers only active flows that are not running yet, with nothing chosen', async () => {
    CrmFollowupsAPI.getConversationRuns.mockResolvedValue(
      respondWith([buildRun()])
    );
    const wrapper = mountSection();
    await flushPromises();

    expect(flowOptions(wrapper)).toEqual(['Boas-vindas']);
    expect(wrapper.find('[data-test="flow-select"] select').element.value).toBe(
      ''
    );
    expect(
      wrapper.find('[data-test="start-run"]').attributes('disabled')
    ).toBeDefined();
  });

  it('starts the chosen flow and reloads', async () => {
    CrmFollowupsAPI.getConversationRuns.mockResolvedValue(respondWith([]));
    CrmFollowupsAPI.startConversationRun.mockResolvedValue({
      data: buildRun(),
    });
    const wrapper = mountSection();
    await flushPromises();

    expect(wrapper.find('[data-test="no-runs"]').exists()).toBe(true);
    await wrapper.find('[data-test="flow-select"] select').setValue('7');
    CrmFollowupsAPI.getConversationRuns.mockResolvedValue(
      respondWith([buildRun()])
    );
    await wrapper.find('form').trigger('submit');
    await flushPromises();

    expect(CrmFollowupsAPI.startConversationRun).toHaveBeenCalledWith(12, 7);
    expect(useAlert).toHaveBeenCalledWith('CRM_FOLLOWUPS.PANEL.STARTED');
    expect(wrapper.findAll('[data-test="active-run"]')).toHaveLength(1);
  });

  it('shows the server message when starting fails', async () => {
    CrmFollowupsAPI.getConversationRuns.mockResolvedValue(respondWith([]));
    CrmFollowupsAPI.startConversationRun.mockRejectedValue({
      response: { data: { message: 'Este follow-up já está rodando' } },
    });
    const wrapper = mountSection();
    await flushPromises();

    await wrapper.find('[data-test="flow-select"] select').setValue('8');
    await wrapper.find('form').trigger('submit');
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith('Este follow-up já está rodando');
  });

  it('says why a pending conversation nobody took is refused', async () => {
    CrmFollowupsAPI.getConversationRuns.mockResolvedValue(respondWith([]));
    CrmFollowupsAPI.startConversationRun.mockRejectedValue({
      response: { data: { reason: 'pending', error: 'Assuma a conversa' } },
    });
    const wrapper = mountSection();
    await flushPromises();

    await wrapper.find('[data-test="flow-select"] select').setValue('8');
    await wrapper.find('form').trigger('submit');
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith('Assuma a conversa');
  });

  it('cancels a run', async () => {
    CrmFollowupsAPI.getConversationRuns.mockResolvedValue(
      respondWith([buildRun()])
    );
    CrmFollowupsAPI.changeConversationRun.mockResolvedValue({
      data: buildRun({ status: 'cancelled' }),
    });
    const wrapper = mountSection();
    await flushPromises();

    CrmFollowupsAPI.getConversationRuns.mockResolvedValue(
      respondWith([buildRun({ status: 'cancelled' })])
    );
    await wrapper.find('[data-test="cancel-run"]').trigger('click');
    await flushPromises();

    expect(CrmFollowupsAPI.changeConversationRun).toHaveBeenCalledWith(
      12,
      90,
      'cancel'
    );
    expect(useAlert).toHaveBeenCalledWith(
      'CRM_FOLLOWUPS.RUN_ACTIONS.CANCELLED'
    );
    expect(wrapper.findAll('[data-test="active-run"]')).toHaveLength(0);
  });

  it('pauses a run and then offers to resume it', async () => {
    CrmFollowupsAPI.getConversationRuns.mockResolvedValueOnce(
      respondWith([buildRun()])
    );
    CrmFollowupsAPI.changeConversationRun.mockResolvedValue({ data: {} });
    const wrapper = mountSection();
    await flushPromises();

    CrmFollowupsAPI.getConversationRuns.mockResolvedValue(
      respondWith([buildRun({ paused_at: '2026-12-17T10:00:00Z' })])
    );
    await wrapper.find('[data-test="pause-run"]').trigger('click');
    await flushPromises();

    expect(CrmFollowupsAPI.changeConversationRun).toHaveBeenCalledWith(
      12,
      90,
      'pause'
    );
    expect(wrapper.find('[data-test="paused"]').exists()).toBe(true);
    await wrapper.find('[data-test="resume-run"]').trigger('click');
    expect(CrmFollowupsAPI.changeConversationRun).toHaveBeenLastCalledWith(
      12,
      90,
      'resume'
    );
  });

  it('says when no flow is turned on', async () => {
    CrmFollowupsAPI.getConversationRuns.mockResolvedValue(respondWith([], []));
    const wrapper = mountSection();
    await flushPromises();

    expect(wrapper.find('[data-test="no-flows"]').exists()).toBe(true);
    expect(wrapper.find('form').exists()).toBe(false);
    // One line only: no second "nothing running" message.
    expect(wrapper.find('[data-test="no-runs"]').exists()).toBe(false);
    expect(wrapper.find('[data-test="followups-count"]').text()).toBe('0');
  });

  it('shows a red error with retry when loading fails', async () => {
    CrmFollowupsAPI.getConversationRuns.mockRejectedValueOnce(
      new Error('offline')
    );
    const wrapper = mountSection();
    await flushPromises();

    const alert = wrapper.find('[role="alert"]');
    expect(alert.text()).toBe('CRM_FOLLOWUPS.PANEL.LOAD_ERROR');
    expect(alert.classes()).toContain('text-n-ruby-11');

    CrmFollowupsAPI.getConversationRuns.mockResolvedValue(
      respondWith([buildRun()])
    );
    await wrapper
      .findAll('button')
      .find(button => button.text() === 'CRM_FOLLOWUPS.RETRY')
      .trigger('click');
    await flushPromises();

    expect(wrapper.findAll('[data-test="active-run"]')).toHaveLength(1);
  });

  it('reloads when the conversation changes', async () => {
    CrmFollowupsAPI.getConversationRuns.mockResolvedValue(respondWith([]));
    const wrapper = mountSection();
    await flushPromises();

    await wrapper.setProps({ conversationId: 13 });
    await flushPromises();

    expect(CrmFollowupsAPI.getConversationRuns).toHaveBeenLastCalledWith(13);
  });
});
