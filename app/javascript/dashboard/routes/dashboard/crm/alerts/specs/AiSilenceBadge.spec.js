import { flushPromises, mount } from '@vue/test-utils';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { useNarrowTouchScreen } from 'dashboard/composables/useNarrowTouchScreen';
import AiSilenceBadge from '../AiSilenceBadge.vue';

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
  askToTake: vi.fn(),
  chat: {},
  settings: {},
}));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch: mocks.dispatch }),
  useMapGetter: name => ({
    value: name === 'getConversationById' ? () => mocks.chat : mocks.chat,
  }),
}));
vi.mock('dashboard/composables/useAttendanceWindows', () => ({
  useAttendanceWindows: () => ({
    partOf: chat => ({ settings: {}, chat, userId: 1, isAdmin: false }),
  }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    currentAccount: { value: { settings: mocks.settings } },
  }),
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
vi.mock('../TakeOverDialog.vue', () => ({
  default: {
    emits: ['take', 'giveBack'],
    data: () => ({ target: null }),
    methods: {
      open(target) {
        this.target = target;
        mocks.askToTake(target);
      },
    },
    template:
      '<div v-if="target"><button data-testid="fake-take" @click="$emit(\'take\')" /><button data-testid="fake-take-give-back" @click="$emit(\'giveBack\')" /></div>',
  },
}));

// needs_guidance is left out on purpose: without it, the AI counts as in doubt.
const handoff = (overrides = {}) => ({
  id: 11,
  status: 'open',
  conversation_id: 42,
  ...overrides,
});

const badgeOf = wrapper => wrapper.find('[data-testid="ai-silence-badge"]');
const detailsOf = wrapper => wrapper.find('[data-testid="ai-silence-details"]');
const textOf = wrapper => wrapper.find('[data-testid="ai-silence-text"]');
const isShown = wrapper => wrapper.emitted('shown').at(-1)[0];

const mounted = [];

const mountBadge = async (conversationId = 42) => {
  const wrapper = mount(AiSilenceBadge, {
    attachTo: document.body,
    props: { conversationId },
    global: {
      stubs: {
        TeleportWithDirection: { template: '<div><slot /></div>' },
        Transition: { template: '<div><slot /></div>' },
      },
      directives: {
        tooltip: (el, { value }) => el.setAttribute('data-tooltip', value),
      },
    },
  });
  mounted.push(wrapper);
  await flushPromises();
  return wrapper;
};

const openBox = async wrapper => {
  await badgeOf(wrapper).trigger('click');
  await flushPromises();
};
const mountOpen = async conversationId => {
  const wrapper = await mountBadge(conversationId);
  await openBox(wrapper);
  return wrapper;
};

afterEach(() => mounted.splice(0).forEach(wrapper => wrapper.unmount()));

describe('Ícone de IA em silêncio na conversa', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: { payload: [handoff()] },
    });
  });

  it('only offers to attend to a role that cannot pass conversations on', async () => {
    denied.add('conversation_assign');
    const wrapper = await mountOpen();

    expect(wrapper.find('[data-testid="ai-silence-attend"]').exists()).toBe(
      true
    );
    expect(textOf(wrapper).text()).toBe('CRM_AI_AGENTS.SILENCE.OPEN_TAKE');
    expect(wrapper.find('[data-testid="ai-silence-give-back"]').exists()).toBe(
      false
    );
    expect(wrapper.find('[data-testid="ai-silence-guide"]').exists()).toBe(
      false
    );

    CrmAiAgentsAPI.acknowledgeHandoff.mockResolvedValue({});
    await wrapper.get('[data-testid="ai-silence-attend"]').trigger('click');
    await flushPromises();
    expect(mocks.askToTake).not.toHaveBeenCalled();
    expect(CrmAiAgentsAPI.acknowledgeHandoff).toHaveBeenCalledWith(11);
  });

  it('shows only an icon when the AI passed the conversation to people', async () => {
    const wrapper = await mountBadge();

    expect(CrmAiAgentsAPI.getHandoffs).toHaveBeenCalledWith({
      conversation_id: 42,
    });
    const label =
      'CRM_AI_AGENTS.SILENCE.TITLE. CRM_AI_AGENTS.SILENCE.OPEN_SHORT';
    const badge = badgeOf(wrapper);
    expect(badge.text()).toBe('');
    expect(badge.attributes('aria-label')).toBe(label);
    expect(badge.attributes('data-tooltip')).toBe(label);
    expect(badge.classes()).toContain('bg-n-amber-3');
    expect(wrapper.get('[role="status"]').text()).toBe(label);
    expect(detailsOf(wrapper).exists()).toBe(false);
    expect(isShown(wrapper)).toBe(true);
  });

  it('opens what the AI could not answer in full and closes it again', async () => {
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: { payload: [handoff({ pending_question: 'Pergunta fictícia' })] },
    });
    const wrapper = await mountBadge();
    const badge = badgeOf(wrapper);
    expect(badge.attributes('aria-expanded')).toBe('false');
    expect(badge.attributes('data-tooltip')).toContain('Pergunta fictícia');

    await openBox(wrapper);
    expect(badge.attributes('aria-expanded')).toBe('true');
    expect(badge.attributes('data-tooltip')).toBe('');
    expect(document.activeElement).toBe(detailsOf(wrapper).element);
    const question = wrapper.get('[data-testid="ai-silence-question"]');
    expect(question.text()).toContain('CRM_AI_AGENTS.PENDING_QUESTION.TITLE');
    expect(question.text()).toContain('Pergunta fictícia');
    expect(textOf(wrapper).text()).toBe('CRM_AI_AGENTS.SILENCE.OPEN_DOUBT');

    await openBox(wrapper);
    expect(detailsOf(wrapper).exists()).toBe(false);
    expect(document.activeElement).toBe(badge.element);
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
    const wrapper = await mountOpen();

    await wrapper.get('[data-testid="ai-silence-give-back"]').trigger('click');
    expect(detailsOf(wrapper).exists()).toBe(false);
    expect(mocks.openDialog).toHaveBeenCalledWith({
      kind: 'handoff',
      id: 11,
      conversationId: 42,
      question: 'Tem desconto para aposentado?',
      summary: 'Perguntou por desconto. Tem desconto para aposentado?',
    });
  });

  it('shows no question line when the alert has none', async () => {
    const wrapper = await mountOpen();

    expect(wrapper.find('[data-testid="ai-silence-question"]').exists()).toBe(
      false
    );
  });

  it('says when a person already attends it', async () => {
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: { payload: [handoff({ status: 'acknowledged' })] },
    });
    const wrapper = await mountBadge();

    expect(badgeOf(wrapper).attributes('aria-label')).toContain(
      'CRM_AI_AGENTS.SILENCE.ATTENDING_SHORT'
    );
    expect(badgeOf(wrapper).classes()).not.toContain('bg-n-amber-3');
    await openBox(wrapper);
    expect(textOf(wrapper).text()).toBe('CRM_AI_AGENTS.SILENCE.ATTENDING');
  });

  it('leaves what the AI could not answer to the guidance once a person attends it', async () => {
    const question = 'Tem desconto para aposentado?';
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: {
        payload: [
          handoff({ status: 'acknowledged', pending_question: question }),
        ],
      },
    });
    const wrapper = await mountOpen();

    expect(wrapper.find('[data-testid="ai-silence-question"]').exists()).toBe(
      false
    );
    expect(wrapper.html()).not.toContain(question);

    await wrapper.find('[data-testid="ai-silence-give-back"]').trigger('click');
    await flushPromises();
    expect(mocks.openDialog).toHaveBeenCalledWith(
      expect.objectContaining({ question })
    );
  });

  it('hides when the AI is answering or the alerts cannot be read', async () => {
    CrmAiAgentsAPI.getHandoffs.mockResolvedValueOnce({
      data: { payload: [] },
    });
    const quiet = await mountBadge();
    expect(badgeOf(quiet).exists()).toBe(false);
    expect(isShown(quiet)).toBe(false);

    CrmAiAgentsAPI.getHandoffs.mockRejectedValueOnce(new Error('forbidden'));
    const blocked = await mountBadge();
    expect(badgeOf(blocked).exists()).toBe(false);
  });

  it('offers giving it back before "Assumir" while the AI has a doubt', async () => {
    const wrapper = await mountOpen();

    const actions = wrapper.get('[data-testid="ai-silence-actions"]');
    expect(
      actions.findAll('button').map(b => b.attributes('data-testid'))
    ).toEqual(['ai-silence-give-back', 'ai-silence-attend']);
    expect(actions.findAll('button')[0].text()).toBe(
      'CRM_AI_AGENTS.GIVE_BACK.OPEN'
    );
    expect(wrapper.find('[data-testid="ai-silence-guide"]').exists()).toBe(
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
      const wrapper = await mountOpen();

      expect(actionsOf(wrapper)).toEqual([
        'ai-silence-give-back',
        'ai-silence-guide',
        'ai-silence-attend',
      ]);
      const guide = wrapper.get('[data-testid="ai-silence-guide"]');
      expect(guide.text()).toBe('CRM_AI_AGENTS.GUIDANCE.OPEN_ADD');
      expect(guide.attributes('aria-label')).toBe(
        'CRM_AI_AGENTS.GUIDANCE.OPEN_SHORT'
      );
      expect(textOf(wrapper).text()).toBe('CRM_AI_AGENTS.SILENCE.OPEN');
    });

    it('gives it back, blocks the buttons meanwhile and hides when done', async () => {
      let finish;
      mocks.give.mockReturnValue(
        new Promise(resolve => {
          finish = resolve;
        })
      );
      const wrapper = await mountOpen();
      const direct = () => wrapper.get('[data-testid="ai-silence-give-back"]');

      await direct().trigger('click');
      expect(detailsOf(wrapper).exists()).toBe(false);
      expect(mocks.give).toHaveBeenCalledWith({
        kind: 'handoff',
        id: 11,
        conversationId: 42,
        question: '',
        summary: '',
      });
      await openBox(wrapper);
      expect(direct().attributes('disabled')).toBeDefined();

      finish();
      await flushPromises();
      expect(direct().attributes('disabled')).toBeUndefined();

      CrmAiAgentsAPI.getHandoffs.mockResolvedValue({ data: { payload: [] } });
      await wrapper.get('[data-testid="fake-direct-done"]').trigger('click');
      await flushPromises();
      expect(mocks.dispatch).toHaveBeenCalledWith('crmAlerts/fetchSummary');
      expect(badgeOf(wrapper).exists()).toBe(false);
    });

    it('goes on to the guidance when the person chooses it there', async () => {
      const wrapper = await mountOpen();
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
        const wrapper = await mountBadge();
        CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
          data: { payload: [handoff({ needs_guidance: true })] },
        });

        await happen(wrapper);
        await flushPromises();
        await openBox(wrapper);
        expect(actionsOf(wrapper)).toEqual([
          'ai-silence-give-back',
          'ai-silence-attend',
        ]);
        await wrapper
          .get('[data-testid="ai-silence-give-back"]')
          .trigger('click');
        expect(mocks.openDialog).toHaveBeenCalled();
        expect(mocks.give).not.toHaveBeenCalled();
      }
    );
  });

  it('takes it over once confirmed, and it can still go back later', async () => {
    CrmAiAgentsAPI.acknowledgeHandoff.mockResolvedValue({});
    const wrapper = await mountOpen();
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: { payload: [handoff({ status: 'acknowledged' })] },
    });

    await wrapper.get('[data-testid="ai-silence-attend"]').trigger('click');
    expect(detailsOf(wrapper).exists()).toBe(false);
    expect(mocks.askToTake).toHaveBeenCalledWith(
      expect.objectContaining({
        conversationId: 42,
        needsGuidance: true,
        untilResolved: false,
      })
    );
    expect(CrmAiAgentsAPI.acknowledgeHandoff).not.toHaveBeenCalled();
    await wrapper.get('[data-testid="fake-take"]').trigger('click');
    await flushPromises();

    expect(CrmAiAgentsAPI.acknowledgeHandoff).toHaveBeenCalledWith(11);
    expect(CrmAiAgentsAPI.resolveHandoff).not.toHaveBeenCalled();
    expect(mocks.alert).toHaveBeenCalledWith('CRM_ALERTS.ATTENDED');
    expect(mocks.dispatch).toHaveBeenCalledWith('crmAlerts/fetchSummary');
    expect(detailsOf(wrapper).exists()).toBe(false);
    await openBox(wrapper);
    expect(wrapper.find('[data-testid="ai-silence-attend"]').exists()).toBe(
      false
    );
    expect(wrapper.find('[data-testid="ai-silence-give-back"]').exists()).toBe(
      true
    );
  });

  it('warns that a pending conversation only comes back once resolved', async () => {
    mocks.chat = { status: 'pending', meta: {} };
    mocks.settings = { new_conversations_pending: true };
    const wrapper = await mountOpen();
    await wrapper.get('[data-testid="ai-silence-attend"]').trigger('click');
    mocks.chat = {};
    mocks.settings = {};

    expect(mocks.askToTake).toHaveBeenCalledWith(
      expect.objectContaining({ untilResolved: true })
    );
  });

  it('opens the guidance for this alert and hides once given back', async () => {
    const wrapper = await mountOpen();
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({ data: { payload: [] } });

    await wrapper.get('[data-testid="ai-silence-give-back"]').trigger('click');
    expect(mocks.openDialog).toHaveBeenCalledWith({
      kind: 'handoff',
      id: 11,
      conversationId: 42,
      question: '',
      summary: '',
    });

    await wrapper.get('[data-testid="fake-guidance-done"]').trigger('click');
    await flushPromises();
    expect(badgeOf(wrapper).exists()).toBe(false);
  });

  it('never shows the alert of the conversation before', async () => {
    const wrapper = await mountOpen();
    CrmAiAgentsAPI.getHandoffs.mockReturnValue(new Promise(() => {}));

    await wrapper.setProps({ conversationId: 43 });
    await flushPromises();

    expect(badgeOf(wrapper).exists()).toBe(false);
    expect(detailsOf(wrapper).exists()).toBe(false);
  });

  it('follows the conversation that is open and live updates', async () => {
    const wrapper = await mountBadge();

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

describe('Ícone de IA em silêncio no celular', () => {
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

  it('gives the buttons a larger touch area', async () => {
    const wrapper = await mountOpen();

    ['ai-silence-give-back', 'ai-silence-attend'].forEach(id => {
      const classes = wrapper.get(`[data-testid="${id}"]`).classes();
      expect(classes).toContain('after:-inset-y-1');
    });
  });
});

describe('Ícone de IA em silêncio e a tecla F8', () => {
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
    await mountBadge();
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
    await mountBadge();
    pressF8();
    await flushPromises();

    expect(mocks.openDialog).toHaveBeenCalledWith(
      expect.objectContaining({ id: 11 })
    );
    expect(mocks.give).not.toHaveBeenCalled();
  });

  it('does nothing without an alert or the right to pass it on', async () => {
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({ data: { payload: [] } });
    const wrapper = await mountBadge();
    pressF8();
    wrapper.unmount();
    mounted.splice(0);

    denied.add('conversation_assign');
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: { payload: [handoff({ needs_guidance: false })] },
    });
    await mountBadge();
    pressF8();
    await flushPromises();

    expect(mocks.give).not.toHaveBeenCalled();
    expect(mocks.openDialog).not.toHaveBeenCalled();
  });

  it('hides the question when a person opened it for good, even with the alert open', async () => {
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: {
        payload: [
          handoff({
            can_give_back: false,
            pending_question: 'Pergunta fictícia de teste',
          }),
        ],
      },
    });
    const wrapper = await mountOpen();

    expect(wrapper.html()).not.toContain('Pergunta fictícia de teste');
    expect(textOf(wrapper).text()).toBe('CRM_AI_AGENTS.SILENCE.TAKEN');
  });

  it('does not offer to give back what a person opened for good', async () => {
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: {
        payload: [
          handoff({
            status: 'acknowledged',
            can_give_back: false,
            pending_question: 'Pergunta fictícia de teste',
          }),
        ],
      },
    });
    const wrapper = await mountOpen();

    expect(wrapper.html()).not.toContain('Pergunta fictícia de teste');
    expect(wrapper.find('[data-testid="ai-silence-give-back"]').exists()).toBe(
      false
    );
    expect(wrapper.find('[data-testid="ai-silence-guide"]').exists()).toBe(
      false
    );
    expect(textOf(wrapper).text()).toBe('CRM_AI_AGENTS.SILENCE.TAKEN');
    expect(wrapper.find('[data-testid="ai-silence-actions"]').exists()).toBe(
      false
    );
  });
});
