import { flushPromises, mount } from '@vue/test-utils';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { useNarrowTouchScreen } from 'dashboard/composables/useNarrowTouchScreen';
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
vi.mock('dashboard/composables/useNarrowTouchScreen', async () => {
  const { ref } = await import('vue');
  const narrow = ref(false);
  return { useNarrowTouchScreen: () => narrow };
});
vi.mock('dashboard/api/crmAiAgents', () => ({
  default: {
    getHandoffs: vi.fn(),
    acknowledgeHandoff: vi.fn(),
    resolveHandoff: vi.fn(),
  },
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

  it('keeps its buttons out of the corner of the floating contact button', async () => {
    const wrapper = await mountNotice();

    const notice = wrapper.get('[data-testid="ai-silence-notice"]');
    expect(notice.classes()).toContain('pe-14');
    expect(notice.classes()).not.toContain('px-3');
  });

  it('shows what the AI could not answer and passes it, with the summary, to the guidance', async () => {
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: {
        payload: [
          handoff({
            pending_question: 'Tem desconto para aposentado?',
            summary: 'Perguntou por desconto. Tem desconto para aposentado?',
          }),
        ],
      },
    });
    const wrapper = await mountNotice();

    const question = wrapper.get('[data-testid="ai-silence-question"]');
    expect(question.text()).toContain('CRM_AI_AGENTS.PENDING_QUESTION.TITLE');
    expect(question.text()).toContain('Tem desconto para aposentado?');

    await wrapper.get('[data-testid="ai-silence-guide"]').trigger('click');
    expect(mocks.openDialog).toHaveBeenCalledWith({
      kind: 'handoff',
      id: 11,
      conversationId: 42,
      question: 'Tem desconto para aposentado?',
      summary: 'Perguntou por desconto. Tem desconto para aposentado?',
    });
  });

  it('shows no question line when the alert has none', async () => {
    const wrapper = await mountNotice();

    expect(wrapper.find('[data-testid="ai-silence-question"]').exists()).toBe(
      false
    );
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

  it('offers only "Assumir" and the guidance, never giving back without it', async () => {
    const wrapper = await mountNotice();

    const actions = wrapper.get('[data-testid="ai-silence-actions"]');
    expect(actions.classes()).toContain('grid-cols-2');
    expect(
      actions.findAll('button').map(b => b.attributes('data-testid'))
    ).toEqual(['ai-silence-attend', 'ai-silence-guide']);
    expect(wrapper.text()).toContain('CRM_AI_AGENTS.GUIDANCE.OPEN_SHORT');
    expect(wrapper.find('[data-testid="ai-silence-give-back"]').exists()).toBe(
      false
    );
  });

  it('takes the conversation over and keeps the guidance for later', async () => {
    CrmAiAgentsAPI.acknowledgeHandoff.mockResolvedValue({});
    const wrapper = await mountNotice();
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: { payload: [handoff({ status: 'acknowledged' })] },
    });

    await wrapper.get('[data-testid="ai-silence-attend"]').trigger('click');
    await flushPromises();

    expect(CrmAiAgentsAPI.acknowledgeHandoff).toHaveBeenCalledWith(11);
    expect(CrmAiAgentsAPI.resolveHandoff).not.toHaveBeenCalled();
    expect(mocks.alert).toHaveBeenCalledWith('CRM_ALERTS.ATTENDED');
    expect(mocks.dispatch).toHaveBeenCalledWith('crmAlerts/fetchSummary');
    expect(wrapper.find('[data-testid="ai-silence-attend"]').exists()).toBe(
      false
    );
    const actions = wrapper.get('[data-testid="ai-silence-actions"]');
    expect(actions.classes()).toContain('grid-cols-1');
    expect(wrapper.find('[data-testid="ai-silence-guide"]').exists()).toBe(
      true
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
      question: '',
      summary: '',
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

describe('Aviso de IA em silêncio no celular', () => {
  const narrowTouch = useNarrowTouchScreen();

  beforeEach(() => {
    vi.clearAllMocks();
    narrowTouch.value = true;
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: {
        payload: [handoff({ pending_question: 'Pergunta fictícia de teste' })],
      },
    });
  });

  afterEach(() => {
    narrowTouch.value = false;
  });

  it('shows a one line strip with the question and the two buttons', async () => {
    const wrapper = await mountNotice();

    const summary = wrapper.get('[data-testid="ai-silence-summary"]');
    expect(summary.text()).toContain('CRM_AI_AGENTS.SILENCE.SHORT_TITLE');
    expect(summary.text()).toContain('Pergunta fictícia de teste');
    expect(summary.classes()).toContain('line-clamp-1');
    expect(wrapper.find('[data-testid="ai-silence-details"]').exists()).toBe(
      false
    );
    expect(wrapper.find('[data-testid="ai-silence-attend"]').exists()).toBe(
      true
    );
    expect(wrapper.find('[data-testid="ai-silence-guide"]').exists()).toBe(
      true
    );
    const notice = wrapper.get('[data-testid="ai-silence-notice"]');
    expect(notice.classes()).not.toContain('pe-14');
  });

  it('opens the full text on tap and closes it again', async () => {
    const wrapper = await mountNotice();
    const toggle = wrapper.get('[data-testid="ai-silence-toggle"]');

    await toggle.trigger('click');
    expect(toggle.attributes('aria-expanded')).toBe('true');
    expect(wrapper.get('[data-testid="ai-silence-details"]').text()).toContain(
      'CRM_AI_AGENTS.SILENCE.OPEN'
    );
    expect(
      wrapper.get('[data-testid="ai-silence-summary"]').classes()
    ).not.toContain('line-clamp-1');

    await toggle.trigger('click');
    expect(wrapper.find('[data-testid="ai-silence-details"]').exists()).toBe(
      false
    );
  });

  it('closes the full text when another conversation opens', async () => {
    const wrapper = await mountNotice();
    await wrapper.get('[data-testid="ai-silence-toggle"]').trigger('click');

    await wrapper.setProps({ conversationId: 43 });
    await flushPromises();

    expect(wrapper.find('[data-testid="ai-silence-details"]').exists()).toBe(
      false
    );
  });
});
