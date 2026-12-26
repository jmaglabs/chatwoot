import { flushPromises, mount } from '@vue/test-utils';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { useNarrowTouchScreen } from 'dashboard/composables/useNarrowTouchScreen';
import AiSilenceNotice from '../AiSilenceNotice.vue';

const denied = vi.hoisted(() => new Set());
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: permission => !denied.has(permission) }),
}));
afterEach(() => denied.clear());

const mocks = vi.hoisted(() => ({
  alert: vi.fn(),
  dispatch: vi.fn(),
  openDialog: vi.fn(),
  give: vi.fn(),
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
vi.mock('../GiveBackDirectDialog.vue', () => ({
  default: {
    emits: ['done', 'failed', 'guide'],
    data: () => ({ target: null }),
    methods: {
      give(target) {
        this.target = target;
        return mocks.give(target);
      },
    },
    template:
      '<div><button data-testid="fake-direct-done" @click="$emit(\'done\')" /><button data-testid="fake-direct-failed" @click="$emit(\'failed\')" /><button data-testid="fake-direct-guide" @click="$emit(\'guide\', target)" /></div>',
  },
}));

// needs_guidance is left out on purpose: without it, the AI counts as in doubt.
const handoff = (overrides = {}) => ({
  id: 11,
  status: 'open',
  conversation_id: 42,
  ...overrides,
});

const summaryOf = wrapper => wrapper.find('[data-testid="ai-silence-summary"]');
const detailsOf = wrapper => wrapper.find('[data-testid="ai-silence-details"]');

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

  it('only offers to attend to a role that cannot pass conversations on', async () => {
    denied.add('conversation_assign');
    const wrapper = await mountNotice();

    expect(wrapper.find('[data-testid="ai-silence-attend"]').exists()).toBe(
      true
    );
    expect(wrapper.find('[data-testid="ai-silence-give-back"]').exists()).toBe(
      false
    );
    expect(wrapper.find('[data-testid="ai-silence-guide"]').exists()).toBe(
      false
    );
  });

  it('shows when the AI passed the conversation to people', async () => {
    const wrapper = await mountNotice();

    expect(CrmAiAgentsAPI.getHandoffs).toHaveBeenCalledWith({
      conversation_id: 42,
    });
    const notice = wrapper.get('[data-testid="ai-silence-notice"]');
    expect(notice.text()).toContain('CRM_AI_AGENTS.SILENCE.TITLE');
    expect(summaryOf(wrapper).text()).toBe('CRM_AI_AGENTS.SILENCE.OPEN_SHORT');
  });

  it('opens what the AI could not answer in full and closes it again', async () => {
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: { payload: [handoff({ pending_question: 'Pergunta fictícia' })] },
    });
    const wrapper = await mountNotice();
    const toggle = wrapper.get('[data-testid="ai-silence-toggle"]');

    expect(toggle.attributes('aria-expanded')).toBe('false');
    expect(summaryOf(wrapper).text()).toBe('Pergunta fictícia');
    expect(summaryOf(wrapper).classes()).toContain('truncate');
    expect(detailsOf(wrapper).exists()).toBe(false);

    await toggle.trigger('click');
    expect(toggle.attributes('aria-expanded')).toBe('true');
    expect(toggle.attributes('aria-controls')).toBe(
      detailsOf(wrapper).attributes('id')
    );
    expect(summaryOf(wrapper).exists()).toBe(false);
    const question = wrapper.get('[data-testid="ai-silence-question"]');
    expect(question.text()).toContain('CRM_AI_AGENTS.PENDING_QUESTION.TITLE');
    expect(question.text()).toContain('Pergunta fictícia');
    expect(detailsOf(wrapper).text()).toContain('CRM_AI_AGENTS.SILENCE.OPEN');

    await toggle.trigger('click');
    expect(detailsOf(wrapper).exists()).toBe(false);
  });

  it('passes what the AI could not answer, with the summary, to the guidance', async () => {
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
    await wrapper.get('[data-testid="ai-silence-toggle"]').trigger('click');

    expect(wrapper.find('[data-testid="ai-silence-question"]').exists()).toBe(
      false
    );
  });

  it('says when a person already attends it', async () => {
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: { payload: [handoff({ status: 'acknowledged' })] },
    });
    const wrapper = await mountNotice();

    expect(summaryOf(wrapper).text()).toBe(
      'CRM_AI_AGENTS.SILENCE.ATTENDING_SHORT'
    );
    await wrapper.get('[data-testid="ai-silence-toggle"]').trigger('click');
    expect(detailsOf(wrapper).text()).toBe(
      'CRM_AI_AGENTS.SILENCE.ATTENDING_DOUBT'
    );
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

  it('offers only "Assumir" and the guidance while the AI has a doubt', async () => {
    const wrapper = await mountNotice();

    const actions = wrapper.get('[data-testid="ai-silence-actions"]');
    expect(
      actions.findAll('button').map(b => b.attributes('data-testid'))
    ).toEqual(['ai-silence-attend', 'ai-silence-guide']);
    expect(wrapper.text()).toContain('CRM_AI_AGENTS.GUIDANCE.OPEN_SHORT');
    expect(wrapper.find('[data-testid="ai-silence-give-back"]').exists()).toBe(
      false
    );
  });

  describe('when the AI has no doubt', () => {
    const actionsOf = wrapper =>
      wrapper
        .get('[data-testid="ai-silence-actions"]')
        .findAll('button')
        .map(button => button.attributes('data-testid'));

    beforeEach(() => {
      mocks.give.mockResolvedValue();
      CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
        data: { payload: [handoff({ needs_guidance: false })] },
      });
    });

    it('offers giving back at once, with the guidance as the second way', async () => {
      const wrapper = await mountNotice();

      expect(actionsOf(wrapper)).toEqual([
        'ai-silence-attend',
        'ai-silence-give-back',
        'ai-silence-guide',
      ]);
      const guide = wrapper.get('[data-testid="ai-silence-guide"]');
      expect(guide.text()).toBe('CRM_AI_AGENTS.GUIDANCE.OPEN_ADD');
      expect(guide.attributes('aria-label')).toBe(
        'CRM_AI_AGENTS.GUIDANCE.OPEN_SHORT'
      );
      await wrapper.get('[data-testid="ai-silence-toggle"]').trigger('click');
      expect(detailsOf(wrapper).text()).toBe('CRM_AI_AGENTS.SILENCE.OPEN');
    });

    it('gives it back, blocks the line meanwhile and hides when done', async () => {
      let finish;
      mocks.give.mockReturnValue(
        new Promise(resolve => {
          finish = resolve;
        })
      );
      const wrapper = await mountNotice();
      const direct = wrapper.get('[data-testid="ai-silence-give-back"]');

      await direct.trigger('click');
      expect(mocks.give).toHaveBeenCalledWith({
        kind: 'handoff',
        id: 11,
        conversationId: 42,
        question: '',
        summary: '',
      });
      expect(direct.attributes('disabled')).toBeDefined();

      finish();
      await flushPromises();
      expect(direct.attributes('disabled')).toBeUndefined();

      CrmAiAgentsAPI.getHandoffs.mockResolvedValue({ data: { payload: [] } });
      await wrapper.get('[data-testid="fake-direct-done"]').trigger('click');
      await flushPromises();
      expect(mocks.dispatch).toHaveBeenCalledWith('crmAlerts/fetchSummary');
      expect(wrapper.find('[data-testid="ai-silence-notice"]').exists()).toBe(
        false
      );
    });

    it('goes on to the guidance when the person chooses it there', async () => {
      const wrapper = await mountNotice();
      await wrapper
        .get('[data-testid="ai-silence-give-back"]')
        .trigger('click');
      await wrapper.get('[data-testid="fake-direct-guide"]').trigger('click');

      expect(mocks.openDialog).toHaveBeenCalledWith(
        expect.objectContaining({ kind: 'handoff', id: 11 })
      );
    });

    it.each([
      [
        'a refusal',
        wrapper =>
          wrapper.get('[data-testid="fake-direct-failed"]').trigger('click'),
      ],
      [
        'a new case',
        () => emitter.emit(BUS_EVENTS.CRM_SUPPORT_CASE_UPDATED, {}),
      ],
    ])(
      'keeps only the guidance when a doubt shows up after %s',
      async (_, happen) => {
        const wrapper = await mountNotice();
        CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
          data: { payload: [handoff({ needs_guidance: true })] },
        });

        await happen(wrapper);
        await flushPromises();
        expect(actionsOf(wrapper)).toEqual([
          'ai-silence-attend',
          'ai-silence-guide',
        ]);
      }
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

  it('keeps the same strip, with taller buttons and a larger touch area', async () => {
    const wrapper = await mountNotice();

    expect(summaryOf(wrapper).text()).toBe('Pergunta fictícia de teste');
    expect(detailsOf(wrapper).exists()).toBe(false);
    ['ai-silence-attend', 'ai-silence-guide'].forEach(id => {
      const classes = wrapper.get(`[data-testid="${id}"]`).classes();
      expect(classes).toContain('!h-8');
      expect(classes).toContain('after:-inset-y-1.5');
    });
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

describe('Aviso de IA em silêncio e a tecla F8', () => {
  const pressF8 = () =>
    document.dispatchEvent(
      new KeyboardEvent('keydown', {
        key: 'F8',
        bubbles: true,
        cancelable: true,
      })
    );

  beforeEach(() => {
    vi.clearAllMocks();
    mocks.give.mockResolvedValue();
  });

  it('gives it back to the AI when it has no doubt, as the button does', async () => {
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: { payload: [handoff({ needs_guidance: false })] },
    });
    await mountNotice();
    pressF8();
    await flushPromises();

    expect(mocks.give).toHaveBeenCalledWith(
      expect.objectContaining({ id: 11, conversationId: 42 })
    );
    expect(mocks.openDialog).not.toHaveBeenCalled();
  });

  it('opens the guidance while the AI has a doubt', async () => {
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: { payload: [handoff()] },
    });
    await mountNotice();
    pressF8();
    await flushPromises();

    expect(mocks.openDialog).toHaveBeenCalledWith(
      expect.objectContaining({ id: 11 })
    );
    expect(mocks.give).not.toHaveBeenCalled();
  });

  it('does nothing without an alert or the right to pass it on', async () => {
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({ data: { payload: [] } });
    const wrapper = await mountNotice();
    pressF8();
    wrapper.unmount();
    mounted.splice(0);

    denied.add('conversation_assign');
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: { payload: [handoff({ needs_guidance: false })] },
    });
    await mountNotice();
    pressF8();
    await flushPromises();

    expect(mocks.give).not.toHaveBeenCalled();
    expect(mocks.openDialog).not.toHaveBeenCalled();
  });

  it('does not offer to give back what a person opened for good', async () => {
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: {
        payload: [handoff({ status: 'acknowledged', can_give_back: false })],
      },
    });
    const wrapper = await mountNotice();

    expect(wrapper.find('[data-testid="ai-silence-give-back"]').exists()).toBe(
      false
    );
    expect(wrapper.find('[data-testid="ai-silence-guide"]').exists()).toBe(
      false
    );
    await wrapper.get('[data-testid="ai-silence-toggle"]').trigger('click');
    expect(detailsOf(wrapper).text()).toContain('CRM_AI_AGENTS.SILENCE.TAKEN');
  });
});
