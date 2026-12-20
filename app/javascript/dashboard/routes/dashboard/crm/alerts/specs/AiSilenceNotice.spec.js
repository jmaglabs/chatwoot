import { flushPromises, mount } from '@vue/test-utils';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import AiSilenceNotice from '../AiSilenceNotice.vue';

const mocks = vi.hoisted(() => ({
  alert: vi.fn(),
  dispatch: vi.fn(),
  openDialog: vi.fn(),
}));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch: mocks.dispatch }),
}));
vi.mock('dashboard/api/crmAiAgents', () => ({
  default: { getHandoffs: vi.fn(), resolveHandoff: vi.fn() },
}));
vi.mock('../GiveBackGuidanceDialog.vue', () => ({
  default: {
    emits: ['done', 'failed'],
    methods: {
      open(target) {
        mocks.openDialog(target);
      },
    },
    template:
      '<button data-testid="fake-guidance-done" @click="$emit(\'done\')" />',
  },
}));

const handoff = (overrides = {}) => ({
  id: 11,
  status: 'open',
  conversation_id: 42,
  ...overrides,
});

const mounted = [];

const mountNotice = async (conversationId = 42) => {
  const wrapper = mount(AiSilenceNotice, { props: { conversationId } });
  mounted.push(wrapper);
  await flushPromises();
  return wrapper;
};

afterEach(() => mounted.splice(0).forEach(wrapper => wrapper.unmount()));

describe('Aviso de IA em silêncio na conversa', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: { payload: [handoff()] },
    });
  });

  it('shows when the AI passed the conversation to people', async () => {
    const wrapper = await mountNotice();

    expect(CrmAiAgentsAPI.getHandoffs).toHaveBeenCalledWith({
      conversation_id: 42,
    });
    const notice = wrapper.get('[data-testid="ai-silence-notice"]');
    expect(notice.text()).toContain('CRM_AI_AGENTS.SILENCE.TITLE');
    expect(notice.text()).toContain('CRM_AI_AGENTS.SILENCE.OPEN');
  });

  it('says when a person already attends it', async () => {
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: { payload: [handoff({ status: 'acknowledged' })] },
    });
    const wrapper = await mountNotice();

    expect(wrapper.text()).toContain('CRM_AI_AGENTS.SILENCE.ATTENDING');
  });

  it('hides when the AI is answering or the alerts cannot be read', async () => {
    CrmAiAgentsAPI.getHandoffs.mockResolvedValueOnce({
      data: { payload: [] },
    });
    const quiet = await mountNotice();
    expect(quiet.find('[data-testid="ai-silence-notice"]').exists()).toBe(
      false
    );

    CrmAiAgentsAPI.getHandoffs.mockRejectedValueOnce(new Error('forbidden'));
    const blocked = await mountNotice();
    expect(blocked.find('[data-testid="ai-silence-notice"]').exists()).toBe(
      false
    );
  });

  it('gives the conversation back to the AI without guidance', async () => {
    CrmAiAgentsAPI.resolveHandoff.mockResolvedValue({
      data: { payload: { id: 11, ai_active: true } },
    });
    const wrapper = await mountNotice();
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({ data: { payload: [] } });

    await wrapper.get('[data-testid="ai-silence-give-back"]').trigger('click');
    await flushPromises();

    expect(CrmAiAgentsAPI.resolveHandoff).toHaveBeenCalledWith(11);
    expect(mocks.alert).toHaveBeenCalledWith(
      'CRM_AI_AGENTS.HANDOFFS.GIVEN_BACK'
    );
    expect(mocks.dispatch).toHaveBeenCalledWith('crmAlerts/fetchSummary');
    expect(wrapper.find('[data-testid="ai-silence-notice"]').exists()).toBe(
      false
    );
  });

  it('opens the guidance for this alert and hides once given back', async () => {
    const wrapper = await mountNotice();
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({ data: { payload: [] } });

    await wrapper.get('[data-testid="ai-silence-guide"]').trigger('click');
    expect(mocks.openDialog).toHaveBeenCalledWith({
      kind: 'handoff',
      id: 11,
      conversationId: 42,
    });

    await wrapper.get('[data-testid="fake-guidance-done"]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-testid="ai-silence-notice"]').exists()).toBe(
      false
    );
  });

  it('follows the conversation that is open and live updates', async () => {
    const wrapper = await mountNotice();

    await wrapper.setProps({ conversationId: 43 });
    await flushPromises();
    expect(CrmAiAgentsAPI.getHandoffs).toHaveBeenLastCalledWith({
      conversation_id: 43,
    });

    CrmAiAgentsAPI.getHandoffs.mockClear();
    emitter.emit(BUS_EVENTS.CRM_AI_HANDOFF_UPDATED, {
      handoff: { conversation_id: 99 },
    });
    await flushPromises();
    expect(CrmAiAgentsAPI.getHandoffs).not.toHaveBeenCalled();

    emitter.emit(BUS_EVENTS.CRM_AI_HANDOFF_UPDATED, {
      handoff: { conversation_id: 43 },
    });
    await flushPromises();
    expect(CrmAiAgentsAPI.getHandoffs).toHaveBeenCalledWith({
      conversation_id: 43,
    });
  });
});
